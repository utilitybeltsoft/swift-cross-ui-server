const root = document.querySelector("[data-browser-root]");
const status = document.querySelector("[data-browser-status]");
const theme = matchMedia("(prefers-color-scheme: dark)");

// Keep the subtree already visible through base.css, including any edits made
// while the script loaded. Only this branch may open dialogs or send events.
if (root.hasAttribute("data-browser-initial-schemes")) {
    const unused = theme.matches ? "light" : "dark";
    root.querySelector(`:scope > [data-browser-scheme="${unused}"]`)?.remove();
    root.removeAttribute("data-browser-initial-schemes");
}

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
        last.control = control;
    } else {
        queue.push({ action, event, value, scope, dark, control });
    }
    void flush();
}

async function postEvent(endpoint, payload) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 15000);
    let response;
    try {
        response = await fetch(endpoint, {
            ...(payload.event === "password-submit" ? { mode: "same-origin", redirect: "error" } : {}),
            method: "POST",
            headers: { "Content-Type": "application/json", "X-SwiftCrossUI-Event": "1" },
            body: JSON.stringify(payload),
            signal: controller.signal
        });
        const stale = response.status === 409;
        if (!response.ok && !stale) {
            const error = new Error(`HTTP ${response.status}`);
            error.status = response.status;
            error.retryAfter = response.headers.has("Retry-After");
            throw error;
        }
        const template = document.createElement("template");
        template.innerHTML = await response.text();
        const next = template.content.firstElementChild;
        if (!next?.dataset.revision || !Number.isSafeInteger(Number(next.dataset.revision))) {
            throw new Error("Invalid SwiftCrossUI fragment");
        }
        return { next, stale };
    } catch (error) {
        // A conflict invalidates queued actions even if the body was interrupted.
        if (response?.status === 409) error.stale = true;
        throw error;
    } finally {
        clearTimeout(timeout);
    }
}

const storageNotices = {
    413: "This change is too large to save. Try a smaller change.",
    507: "Session storage is full. Try again later."
};

function transient(error) {
    // Retrying the same edit cannot free storage or shrink the snapshot.
    if (storageNotices[error.status]) return false;
    return !error.status || error.status === 408 || error.status === 429 || error.status >= 500;
}

function reloadButton() {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = "Reload";
    button.onclick = () => location.reload();
    return button;
}

// Wait inside the same flush so a later event cannot overtake an unresolved edit.
function waitForRetry(text) {
    return new Promise(resolve => {
        const retry = document.createElement("button");
        retry.type = "button";
        retry.textContent = "Retry";
        const resume = () => {
            window.removeEventListener("online", resume);
            root.inert = false;
            status.textContent = "Reconnecting…";
            resolve();
        };
        retry.onclick = resume;
        window.addEventListener("online", resume);
        closeModals(root);
        root.inert = true;
        status.replaceChildren(text + " ", retry, " ", reloadButton());
        retry.focus();
    });
}

async function deliver(endpoint, payload, supportsResync) {
    const edit = payload.event === "input" || payload.event === "change";
    const refresh = payload.event === "color-scheme";
    const limited = "Too many new sessions from this network. Try again later.";
    let failure;
    try {
        return await postEvent(endpoint, payload);
    } catch (error) {
        if (!supportsResync) {
            if (error.stale) throw error;
            return { notice: refresh ? "Could not update the color scheme."
                : error.status === 400 ? "The server rejected a change. Check your input."
                : storageNotices[error.status] ?? "Could not confirm an update. Check your changes." };
        }
        failure = error;
    } finally {
        if (payload.event === "password-submit") payload.value = "";
    }

    // Only retry edits and read-only renders. Always use the original revision
    // and request ID, including when an earlier attempt may have committed.
    const check = { ...payload, action: "", event: "resync", value: "" };
    let retry = (edit || refresh) && transient(failure) && !failure.retryAfter;
    if (retry) await new Promise(resolve => setTimeout(resolve, 350));
    for (;;) {
        if (retry) {
            try {
                return await postEvent(endpoint, payload);
            } catch (error) {
                failure = error;
            }
        }
        // A click or submission may already have run. Ask for the result
        // without resending its value or invoking its handler again.
        try {
            const current = await postEvent(endpoint, check);
            if (refresh || current.stale || Number(current.next.dataset.revision) !== payload.revision) {
                return current;
            }
            if (!edit || !transient(failure)) {
                const notice = failure.status === 429 ? limited
                    : failure.status === 503 ? "The server is busy. Try again later."
                    : failure.status === 400 ? "The server rejected the change. Check your input and try again."
                    : storageNotices[failure.status] ?? "Could not confirm the action. Check the refreshed page before trying again.";
                return { ...current, notice };
            }
        } catch (error) {
            if (!transient(error)) throw error;
        }
        retry = edit && transient(failure);
        await waitForRetry(failure.status === 429 ? limited
            : retry ? "Your edit hasn't been confirmed." : "Couldn't refresh the page.");
    }
}

async function flush() {
    if (sending) return;
    sending = true;
    let deliveryNotice = "";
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
            const field = message.event === "password-submit" ? message.control : null;
            if (field) {
                if (!root.contains(field) || field.disabled || field.value !== message.value) continue;
                if (location.protocol !== "https:" || endpoint.protocol !== "https:" || endpoint.origin !== location.origin) {
                    status.textContent = "Passwords require an HTTPS page and an event URL on the same origin.";
                    continue;
                }
                if (new TextEncoder().encode(message.value).length > 1024) {
                    status.textContent = "The password exceeds the 1,024-byte limit.";
                    continue;
                }
                field.value = "";
            }
            const supportsResync = fragment.hasAttribute("data-browser-resync");
            const payload = {
                action: message.action,
                event: message.event,
                value: message.value,
                revision: Number(fragment.dataset.revision),
                dark: message.dark
            };
            if (supportsResync && !refresh) payload.requestID = crypto.randomUUID?.();
            if (field) message.value = "";
            const { next, stale, notice } = await deliver(endpoint, payload, supportsResync);
            if (!next) {
                // A host without recovery cannot confirm a lost reply. Keep
                // later events at the last known revision and never replay this one.
                deliveryNotice = notice;
                status.textContent = notice;
                continue;
            }
            const conflict = stale && (!refresh || queue.length > 0);
            if (stale || notice) queue.length = 0;
            updating = true;
            syncNode(fragment, next, stale || !!notice, message.control);
            updateBrowserControls();
            updating = false;
            if (!refresh && message.dark !== theme.matches) schemePending = true;
            status.textContent = conflict
                ? "The page changed in another tab. Review your changes." : notice ?? deliveryNotice;
        } catch {
            updating = false;
            queue.length = 0;
            closeModals(root);
            status.replaceChildren("Could not refresh the page. ", reloadButton());
            break;
        }
    }
    sending = false;
}

function syncNode(node, next, restoreFields = false, control = null) {
    // A binding may keep its previous value. Follow the event's path even when
    // the markup is identical, since live values and checked state can differ.
    const reconcile = node.nodeType === Node.ELEMENT_NODE && (restoreFields || node.contains(control));
    if (reconcile || !node.isEqualNode(next)) {
        // Never carry a password into a replacement field, especially a text input.
        const changedPassword = (node.type === "password" || next.type === "password")
            && (node.type !== next.type || node.dataset.action !== next.dataset.action
                || node.dataset.events !== next.dataset.events || node.placeholder !== next.placeholder);
        if (changedPassword || node.nodeName !== next.nodeName || node.nodeType !== next.nodeType
            || (node.dataset?.browserKey !== next.dataset?.browserKey)) {
            closeModals(node);
            node.replaceWith(next.cloneNode(true));
            return;
        }
        if (node.nodeType !== Node.ELEMENT_NODE) {
            node.data = next.data;
            return;
        }
        const isField = node.matches("input, textarea, select");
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
            if (existing[index]) syncNode(existing[index], child, restoreFields, control);
            else node.append(child.cloneNode(true));
        });
        for (const child of existing.slice(next.childNodes.length).reverse()) {
            closeModals(child);
            child.remove();
        }
        if (isField && node.value !== liveValue) node.value = liveValue;
        if (node.type === "checkbox" && !pendingEdit) node.checked = next.checked;
    }
}

const passwordSubmitField = "input[type=password]:enabled[data-events~=password-submit]";
root.addEventListener("click", event => {
    const button = event.target.closest("button:is([data-action], [data-browser-password-submit]):enabled");
    if (!button || !root.contains(button) || event.defaultPrevented) return;
    event.preventDefault();
    if (button.hasAttribute("data-browser-password-submit")) {
        // webSubmitButton creates a private VStack for just this field and its button.
        const fields = button.closest(".stack")?.querySelectorAll('input[type="password"]');
        if (fields?.length === 1 && fields[0].matches(passwordSubmitField)) {
            send(fields[0], "password-submit", fields[0].value);
        }
    } else {
        send(button, "click");
    }
});

const segments = typeof Intl.Segmenter === "function" ? new Intl.Segmenter() : null;
function inputValue(target) {
    return target.type === "password"
        ? String(segments ? [...segments.segment(target.value)].length : Array.from(target.value).length)
        : target.value;
}

root.addEventListener("input", ({ target }) => {
    // Color pickers preview locally. Send Swift's input event when the user commits the color.
    if (target.type === "color") return;
    if (target.matches("textarea, input[data-events~=input]")) send(target, "input", inputValue(target));
});

root.addEventListener("change", ({ target }) => {
    if (target.matches("select, input[data-events~=change]") && target.reportValidity()) {
        send(target, "change", target.type === "checkbox" ? String(target.checked) : target.value);
    } else if (target.type === "color") {
        send(target, "input", target.value);
    }
});

// A required date can be empty while editing individual segments. On leaving
// the picker, restore the last server value without sending a synthetic change.
root.addEventListener("focusout", ({ target }) => {
    if (target.matches(".date-picker > input:required") && target.validity.valueMissing) {
        target.value = target.defaultValue;
    }
});

root.addEventListener("keydown", event => {
    const { target, key } = event;
    if (key === "Enter" && !event.isComposing && target.matches('input[type="text"], input[type="password"]')) {
        event.preventDefault();
        if (target.matches(passwordSubmitField)) {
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

function closeModals(container) {
    if (container.nodeType !== Node.ELEMENT_NODE) return;
    // Close before detaching so the browser can return focus to the previous dialog.
    const selector = "dialog[data-browser-modal][open]";
    for (const dialog of [...container.querySelectorAll(selector)].reverse()) dialog.close();
    if (container.matches(selector)) container.close();
}

const focusRequests = new WeakMap();
function updateBrowserControls() {
    for (const field of root.querySelectorAll("[data-browser-focus]")) {
        const request = field.dataset.browserFocus;
        if (focusRequests.has(field) && focusRequests.get(field) !== request) field.focus();
        focusRequests.set(field, request);
    }
    for (const modal of root.querySelectorAll("dialog[data-browser-modal]:not([open])")) {
        modal.showModal();
    }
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
