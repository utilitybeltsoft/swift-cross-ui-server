const root = document.querySelector("[data-browser-root]");
const status = document.querySelector("[data-browser-status]");
const theme = matchMedia("(prefers-color-scheme: dark)");
const queue = [];
let sending = false;
let updating = false;
let schemePending = false;

function send(control, event, value = "") {
    const action = control?.dataset.action;
    if (!action || !control.dataset.events.split(" ").includes(event) || updating) return;

    // Keep only the latest value for consecutive edits awaiting transmission.
    const last = queue.at(-1);
    const { browserScope: scope, browserScheme: scheme } = root.firstElementChild.dataset;
    // Swift views can put different controls at the same path in each scheme.
    const dark = scheme ? scheme === "dark" : theme.matches;
    if (event === "input" && last?.event === event && last.action === action
        && last.scope === scope && last.dark === dark) {
        last.value = value;
    } else {
        const passwordField = event === "password-submit" ? control : null;
        queue.push({ action, event, value, scope, dark, passwordField });
    }
    void flush();
}

async function flush() {
    if (sending) return;
    sending = true;
    while (queue.length || schemePending) {
        const fragment = root.firstElementChild;
        let message = queue.shift();
        const refresh = !message;
        if (refresh) {
            // Recheck after pending actions and coalesce changes during a request.
            schemePending = false;
            const scheme = fragment.dataset.browserScheme;
            if (!scheme || (scheme === "dark") === theme.matches) continue;
            message = { action: "", event: "color-scheme", value: "", dark: theme.matches };
        } else if (message.scope !== fragment.dataset.browserScope) continue;
        try {
            const endpoint = new URL(root.dataset.browserRoot, document.baseURI);
            const field = message.passwordField;
            if (field) {
                if (!root.contains(field) || field.disabled || field.value !== message.value) continue;
                if (location.protocol !== "https:" || endpoint.protocol !== "https:" || endpoint.origin !== location.origin) {
                    status.textContent = "Passwords require an HTTPS page and an event URL on the same site.";
                    continue;
                }
                if (new TextEncoder().encode(message.value).length > 1024) {
                    status.textContent = "The password exceeds the 1,024-byte limit.";
                    continue;
                }
                field.value = "";
            }
            const response = await fetch(endpoint, {
                ...(field ? { mode: "same-origin", redirect: "error" } : {}),
                method: "POST",
                headers: { "Content-Type": "application/json", "X-SwiftCrossUI-Event": "1" },
                body: JSON.stringify({
                    action: message.action,
                    event: message.event,
                    value: message.value,
                    revision: Number(fragment.dataset.revision),
                    dark: message.dark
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

            const discardedAction = response.status === 409 && (!refresh || queue.length > 0);
            if (response.status === 409) queue.length = 0;
            updating = true;
            syncNode(fragment, next);
            updateBrowserControls();
            updating = false;
            if (!refresh && message.dark !== theme.matches) schemePending = true;
            status.textContent = discardedAction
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
        // Never carry a password into a replacement field, especially a text input.
        const changedPassword = (node.type === "password" || next.type === "password")
            && (node.type !== next.type || node.dataset.action !== next.dataset.action
                || node.dataset.events !== next.dataset.events || node.placeholder !== next.placeholder);
        if (changedPassword || node.nodeName !== next.nodeName || node.nodeType !== next.nodeType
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
function inputValue(target) {
    return target.type === "password"
        ? String(segments ? [...segments.segment(target.value)].length : Array.from(target.value).length)
        : target.value;
}

root.addEventListener("input", ({ target }) => {
    if (target.matches("textarea, input[data-events~=input]")) send(target, "input", inputValue(target));
});

root.addEventListener("change", ({ target }) => {
    if (target.matches("select, input[data-events~=change]") && target.reportValidity()) {
        send(target, "change", target.type === "checkbox" ? String(target.checked) : target.value);
    }
    if (target.type === "color") send(target, "input", target.value);
});

root.addEventListener("keydown", event => {
    const { target, key } = event;
    if (key === "Enter" && !event.isComposing && target.matches('input[type="text"], input[type="password"]')) {
        event.preventDefault();
        if (target.matches("input[type=password][data-events~=password-submit]")) {
            if (!event.repeat) send(target, "password-submit", target.value);
        } else {
            send(target, "submit", inputValue(target));
        }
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

function syncColorScheme() {
    schemePending = true;
    void flush();
}

window.addEventListener("resize", updateMetrics);
theme.addEventListener("change", () => {
    updateMetrics();
    syncColorScheme();
});
updateBrowserControls();
syncColorScheme();
