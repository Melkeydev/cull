const install = document.querySelector("#install");
const viewer = document.querySelector("#viewer");
const copy = install.querySelector(".copy");
const statusText = copy.querySelector("span");

document.querySelector(".download").addEventListener("click", () => {
  document.querySelector(".compatibility").textContent = "Open Cull.zip and drag Cull to Applications.";
});

// Keep the links usable when JavaScript or native dialogs are unavailable.
function openWith(link, dialog, prepare) {
  if (!dialog.showModal) return;
  link.setAttribute("aria-haspopup", "dialog");
  link.addEventListener("click", (event) => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    prepare();
    dialog.showModal();
  });
}

for (const dialog of [install, viewer]) {
  dialog.querySelector(".close").addEventListener("click", () => dialog.close());
  dialog.addEventListener("click", (event) => {
    if (event.target !== dialog) return;
    const { top, right, bottom, left } = dialog.getBoundingClientRect();
    if (event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom) {
      dialog.close();
    }
  });
}

for (const preview of document.querySelectorAll(".window")) {
  openWith(preview, viewer, () => {
    const image = viewer.querySelector("img");
    image.src = preview.href;
    image.alt = preview.querySelector("img").alt;
  });
}

let copyTimeout;
function resetCopy() {
  clearTimeout(copyTimeout);
  statusText.textContent = install.querySelector('[value="brew"]').checked ? "Copy commands" : "Copy command";
}

openWith(document.querySelector(".terminal"), install, resetCopy);
install.addEventListener("change", resetCopy);
copy.addEventListener("click", async () => {
  const method = install.querySelector(":checked");
  const code = install.querySelector(`.${method.value} pre code`);
  try {
    await navigator.clipboard.writeText(code.textContent);
    if (!method.checked) return;
    statusText.textContent = "Copied";
  } catch {
    const selection = window.getSelection();
    selection.selectAllChildren(code);
    statusText.textContent = "Selected. Copy manually.";
  }
  clearTimeout(copyTimeout);
  copyTimeout = setTimeout(resetCopy, 2500);
});
