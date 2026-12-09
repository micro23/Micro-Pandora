const copyButton = document.getElementById("copy-install");
const command = document.getElementById("install-command");
const status = document.getElementById("install-status");

copyButton.hidden = false;
copyButton.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(command.textContent.trim());
    status.textContent = "Copied. Paste into your terminal.";
  } catch {
    command.closest("details").open = true;
    const selection = window.getSelection();
    if (selection) {
      const range = document.createRange();
      range.selectNodeContents(command);
      selection.removeAllRanges();
      selection.addRange(range);
    }
    status.textContent = "Copy the command shown below.";
  }
});
