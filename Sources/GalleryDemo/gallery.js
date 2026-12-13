const gallery = document.querySelector("#gallery");
const status = document.querySelector("#gallery-status");
const theme = matchMedia("(prefers-color-scheme: dark)");
const queue = [];
let sending = false;
let updating = false;

function send(control, event, value = "") {
    const action = control?.dataset.action;
    if (!action || !control.dataset.events.split(" ").includes(event) || updating) return;

    // Keep only the latest value for consecutive edits awaiting transmission.
    const last = queue.at(-1);
    if (event === "input" && last?.event === event && last.action === action) {
        last.value = value;
    } else {
        queue.push({ action, event, value, pane: gallery.querySelector("[data-pane]")?.dataset.pane });
    }
    void flush();
}

async function flush() {
    if (sending) return;
    sending = true;
    while (queue.length) {
        const message = queue.shift();
        if (message.pane !== gallery.querySelector("[data-pane]")?.dataset.pane) continue;
        const root = gallery.firstElementChild;
        const form = root.querySelector("form");
        try {
            const response = await fetch(form.getAttribute("action"), {
                method: "POST",
                headers: { "Content-Type": "application/json", "X-Swift-Gallery": "1" },
                body: JSON.stringify({ ...message, revision: Number(root.dataset.revision), dark: theme.matches })
            });
            if (!response.ok && response.status !== 409) throw new Error(`HTTP ${response.status}`);
            const template = document.createElement("template");
            template.innerHTML = await response.text();
            const next = template.content.firstElementChild;
            if (!next?.hasAttribute("data-revision")) throw new Error("Invalid gallery fragment");

            if (response.status === 409) queue.length = 0;
            updating = true;
            syncNode(root, next);
            updateBrowserControls();
            updating = false;
            status.textContent = response.status === 409
                ? "The gallery changed in another tab. Try that action again." : "";
        } catch (error) {
            updating = false;
            console.error(error);
            status.textContent = "Could not update the gallery. Try again.";
        }
    }
    sending = false;
}

function syncNode(node, next) {
    if (!node.isEqualNode(next)) {
        if (node.nodeName !== next.nodeName || node.nodeType !== next.nodeType
            || (node.dataset?.pane && node.dataset.pane !== next.dataset.pane)) {
            node.replaceWith(next.cloneNode(true));
            return;
        }
        if (node.nodeType === Node.TEXT_NODE) {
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

gallery.addEventListener("submit", event => {
    event.preventDefault();
    send(event.submitter ?? event.target.querySelector("button[data-action]"), "click");
});

const segments = typeof Intl.Segmenter === "function" ? new Intl.Segmenter() : null;
gallery.addEventListener("input", ({ target }) => {
    const value = target.type === "password"
        ? String(segments ? [...segments.segment(target.value)].length : Array.from(target.value).length)
        : target.value;
    if (target.matches("textarea, input:not([type=checkbox]):not([type=date])")) send(target, "input", value);
});

gallery.addEventListener("change", ({ target }) => {
    if (target.matches('select, input[type="date"], input[type="checkbox"]')) {
        send(target, "change", target.type === "checkbox" ? String(target.checked) : target.value);
    }
    if (target.type === "color") send(target, "input", target.value);
});

gallery.addEventListener("keydown", event => {
    const { target, key } = event;
    if (key === "Enter" && !event.isComposing && target.matches('input[type="text"]')) {
        event.preventDefault();
        send(target, "submit", target.value);
    }
    const list = target.closest(".selectable-list");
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
    gallery.addEventListener(event, ({ target, relatedTarget, pointerType }) => {
        const hover = target.closest('[data-events~="hover"]');
        if (hover && pointerType !== "touch" && !hover.contains(relatedTarget)) send(hover, "hover", value);
    });
}

const dragType = "application/x-swiftcrossui-gallery-item";
gallery.addEventListener("dragstart", event => {
    const source = event.target.closest('button[data-control="drag-source"]');
    if (!source) return;
    event.dataTransfer.setData(dragType, "gallery-item");
    if (source.getAttribute("aria-pressed") !== "true") send(source, "click");
});
gallery.addEventListener("dragover", event => {
    if (event.target.closest('button[data-control="drop-target"]') && event.dataTransfer.types.includes(dragType)) {
        event.preventDefault();
    }
});
gallery.addEventListener("drop", event => {
    const target = event.target.closest('button[data-control="drop-target"]');
    if (target && event.dataTransfer.getData(dragType) === "gallery-item") {
        event.preventDefault();
        send(target, "click");
    }
});

let focusRequest;
function updateBrowserControls() {
    const field = gallery.querySelector('[data-control^="focus-target-"]');
    if (focusRequest && field && field.dataset.control !== focusRequest) field.focus();
    focusRequest = field?.dataset.control;
    const dialog = gallery.querySelector("dialog");
    if (dialog && !dialog.open) dialog.showModal();
    updateViewport();
}

gallery.addEventListener("cancel", event => {
    event.preventDefault();
    send(event.target.querySelector('[data-control="dismiss"]'), "click");
}, true);

function updateViewport() {
    const readout = gallery.querySelector('[data-control="pane-width"]');
    if (readout) readout.textContent = `Pane width: ${Math.round(readout.closest("[data-pane]").clientWidth)} px`;
    const scheme = gallery.querySelector('[data-control="color-scheme"]');
    if (scheme) scheme.textContent = theme.matches ? "Browser theme: dark" : "Browser theme: light";
}

window.addEventListener("resize", updateViewport);
theme.addEventListener("change", updateViewport);
updateBrowserControls();
