const root = document.querySelector("[data-browser-root]");
const status = document.querySelector("[data-browser-status]");
const theme = matchMedia("(prefers-color-scheme: dark)");
const queue = [];
let sending = false;
let updating = false;

function send(control, event, value = "") {
    const action = control?.dataset.action;
    if (!action || !control.dataset.events.split(" ").includes(event) || updating) return;

    // Keep only the latest value for consecutive edits awaiting transmission.
    const last = queue.at(-1);
    const scope = root.firstElementChild.dataset.browserScope;
    if (event === "input" && last?.event === event && last.action === action && last.scope === scope) {
        last.value = value;
    } else {
        queue.push({ action, event, value, scope });
    }
    void flush();
}

async function flush() {
    if (sending) return;
    sending = true;
    while (queue.length) {
        const message = queue.shift();
        const fragment = root.firstElementChild;
        if (message.scope !== fragment.dataset.browserScope) continue;
        try {
            const response = await fetch(root.dataset.browserRoot, {
                method: "POST",
                headers: { "Content-Type": "application/json", "X-SwiftCrossUI-Event": "1" },
                body: JSON.stringify({
                    action: message.action,
                    event: message.event,
                    value: message.value,
                    revision: Number(fragment.dataset.revision),
                    dark: theme.matches
                })
            });
            if (response.status === 400 || response.status === 503) {
                queue.length = 0;
                status.textContent = response.status === 400
                    ? "Reload the page and try again." : "The server is busy. Try again later.";
                break;
            }
            if (!response.ok && response.status !== 409) throw new Error(`HTTP ${response.status}`);
            const template = document.createElement("template");
            template.innerHTML = await response.text();
            const next = template.content.firstElementChild;
            if (!next?.hasAttribute("data-revision")) throw new Error("Invalid SwiftCrossUI fragment");

            if (response.status === 409) queue.length = 0;
            updating = true;
            syncNode(fragment, next);
            updateBrowserControls();
            updating = false;
            status.textContent = response.status === 409
                ? "The page changed in another tab. Try that action again." : "";
        } catch (error) {
            updating = false;
            console.error(error);
            status.textContent = "Could not update the page. Try again.";
        }
    }
    sending = false;
}

function syncNode(node, next) {
    if (!node.isEqualNode(next)) {
        if (node.nodeName !== next.nodeName || node.nodeType !== next.nodeType
            || (node.dataset?.browserKey !== next.dataset?.browserKey)) {
            node.replaceWith(next.cloneNode(true));
            return;
        }
        if (node.nodeType !== Node.ELEMENT_NODE) {
            node.data = next.data;
            return;
        }
        const isField = node.matches("input:not([type=hidden]), textarea, select");
        const pendingEdit = isField && queue.some(({ action }) => action === node.dataset.action);
        const keepValue = isField && (node.type === "password" || pendingEdit);
        const liveValue = keepValue ? node.value : next.value;

        for (const { name } of [...node.attributes]) {
            if (!next.hasAttribute(name) && !(name === "open" && node.matches("dialog"))) {
                node.removeAttribute(name);
            }
        }
        for (const { name, value } of next.attributes) {
            if (node.getAttribute(name) !== value) node.setAttribute(name, value);
        }
        const existing = [...node.childNodes];
        [...next.childNodes].forEach((child, index) => {
            if (existing[index]) syncNode(existing[index], child);
            else node.append(child.cloneNode(true));
        });
        existing.slice(next.childNodes.length).forEach(child => child.remove());
        if (isField && node.value !== liveValue) node.value = liveValue;
        if (node.type === "checkbox" && !pendingEdit) node.checked = next.checked;
    }
}

root.addEventListener("submit", event => {
    event.preventDefault();
    send(event.submitter ?? event.target.querySelector("button[data-action]"), "click");
});

const segments = typeof Intl.Segmenter === "function" ? new Intl.Segmenter() : null;
root.addEventListener("input", ({ target }) => {
    const value = target.type === "password"
        ? String(segments ? [...segments.segment(target.value)].length : Array.from(target.value).length)
        : target.value;
    if (target.matches("textarea, input:not([type=checkbox]):not([type=date])")) send(target, "input", value);
});

root.addEventListener("change", ({ target }) => {
    if (target.matches('select, input[type="date"], input[type="checkbox"]')) {
        send(target, "change", target.type === "checkbox" ? String(target.checked) : target.value);
    }
    if (target.type === "color") send(target, "input", target.value);
});

root.addEventListener("keydown", event => {
    const { target, key } = event;
    if (key === "Enter" && !event.isComposing && target.matches('input[type="text"]')) {
        event.preventDefault();
        send(target, "submit", target.value);
    }
    const list = target.closest("[data-browser-selection-list]");
    if (!list || !["ArrowUp", "ArrowDown", "Home", "End"].includes(key)) return;
    const buttons = [...list.querySelectorAll("button")];
    const index = buttons.indexOf(target);
    if (index < 0) return;
    event.preventDefault();
    const next = { ArrowUp: Math.max(0, index - 1), ArrowDown: Math.min(buttons.length - 1, index + 1),
        Home: 0, End: buttons.length - 1 }[key];
    buttons[next].focus();
    send(buttons[next], "click");
});

for (const [event, value] of [["pointerover", "true"], ["pointerout", "false"]]) {
    root.addEventListener(event, ({ target, relatedTarget, pointerType }) => {
        const hover = target.closest('[data-events~="hover"]');
        if (hover && pointerType !== "touch" && !hover.contains(relatedTarget)) send(hover, "hover", value);
    });
}

const dragType = "application/x-swiftcrossui-drag-group";
root.addEventListener("dragstart", event => {
    const source = event.target.closest("[data-browser-drag-source]");
    if (!source) return;
    event.dataTransfer.setData(dragType, source.dataset.browserDragSource);
    send(source, "dragstart");
});
root.addEventListener("dragover", event => {
    if (event.target.closest("[data-browser-drop-target]") && event.dataTransfer.types.includes(dragType)) {
        event.preventDefault();
    }
});
root.addEventListener("drop", event => {
    const target = event.target.closest("[data-browser-drop-target]");
    if (target && event.dataTransfer.types.includes(dragType)
        && event.dataTransfer.getData(dragType) === target.dataset.browserDropTarget) {
        event.preventDefault();
        send(target, "drop");
    }
});

const focusRequests = new WeakMap();
function updateBrowserControls() {
    for (const field of root.querySelectorAll("[data-browser-focus]")) {
        const request = field.dataset.browserFocus;
        if (focusRequests.has(field) && focusRequests.get(field) !== request) field.focus();
        focusRequests.set(field, request);
    }
    const modal = root.querySelector("dialog[data-browser-modal]");
    if (modal && !modal.open) modal.showModal();
    updateMetrics();
}

root.addEventListener("cancel", event => {
    const dismiss = event.target.querySelector("[data-browser-dismiss]");
    if (!dismiss) return;
    event.preventDefault();
    send(dismiss, "click");
}, true);

function updateMetrics() {
    for (const output of root.querySelectorAll("[data-browser-metric]")) {
        switch (output.dataset.browserMetric) {
            case "container-width":
                output.textContent = String(output.closest("[data-browser-key], [data-browser-root]").clientWidth);
                break;
            case "color-scheme":
                output.textContent = theme.matches ? "dark" : "light";
                break;
        }
    }
}

window.addEventListener("resize", updateMetrics);
theme.addEventListener("change", updateMetrics);
updateBrowserControls();
