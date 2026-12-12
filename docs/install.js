"use strict";

const button = document.getElementById("copy-install");
const command = document.getElementById("install-command");
const statusLine = document.getElementById("install-status");

button.hidden = false;
button.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(command.textContent.trim());
    statusLine.textContent = "Copied. Paste into an Omarchy terminal.";
  } catch {
    const selection = window.getSelection();
    if (selection) {
      selection.selectAllChildren(command);
      statusLine.textContent = "Command selected. Press Ctrl+C to copy.";
    } else {
      statusLine.textContent = "Select the command above and copy it manually.";
    }
  }
});
