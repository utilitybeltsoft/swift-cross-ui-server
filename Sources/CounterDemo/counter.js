const counter = document.querySelector("#counter");
const errorMessage = document.querySelector("#counter-error");

counter.addEventListener("submit", async (event) => {
    event.preventDefault();

    const form = event.target;
    const button = form.querySelector("button");
    if (button.disabled) return;

    const hadFocus = document.activeElement === button;
    button.disabled = true;
    errorMessage.textContent = "";

    try {
        const actionID = form.elements.namedItem("action").value;
        // The input named "action" also appears as form.action. Read the URL attribute.
        const response = await fetch(form.getAttribute("action"), {
            method: "POST",
            headers: {
                "Content-Type": "application/x-www-form-urlencoded",
                "X-Counter-Fragment": "1"
            },
            body: `action=${encodeURIComponent(actionID)}`
        });
        if (!response.ok) throw new Error(`Server returned HTTP ${response.status}`);

        counter.innerHTML = await response.text();
        if (hadFocus) counter.querySelector("button")?.focus();
    } catch (error) {
        console.error(error);
        errorMessage.textContent = "Could not update the counter. Try again.";
        button.disabled = false;
        if (hadFocus) button.focus();
    }
});
