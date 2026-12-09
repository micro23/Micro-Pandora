const copyButton = document.getElementById("copy-install");
const command = document.getElementById("install-command");
const status = document.getElementById("install-status");
const details = command.closest("details");
const summary = details.querySelector("summary");
const repository = "https://github.com/micro23/Micro-Pandora";
const api = "https://api.github.com/repos/micro23/Micro-Pandora";
const stableTag = /^v(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})$/;
const fullCommit = /^[0-9a-f]{40}$/;

function isCommit(value) {
  return typeof value === "string" && value.length === 40 && fullCommit.test(value);
}

async function getMetadata(path, signal) {
  const response = await fetch(`${api}${path}`, { cache: "no-store", redirect: "error", signal });
  if (!response.ok) throw new Error("GitHub could not confirm the latest release.");
  return response.json();
}

async function latestInstallRelease() {
  const signal = AbortSignal.timeout(5000);
  const release = await getMetadata("/releases/latest", signal);
  const tag = release.tag_name;
  if (release.draft !== false || release.prerelease !== false
      || typeof tag !== "string" || tag !== tag.trim() || !stableTag.test(tag)) {
    throw new Error("GitHub did not return a stable release.");
  }

  const ref = await getMetadata(`/git/ref/tags/${tag}`, signal);
  let object = ref.object;
  if (ref.ref !== `refs/tags/${tag}`) throw new Error("GitHub returned a different release tag.");
  for (let depth = 0; depth < 4 && object?.type === "tag" && isCommit(object.sha); depth++) {
    object = (await getMetadata(`/git/tags/${object.sha}`, signal)).object;
  }
  if (object?.type !== "commit" || !isCommit(object.sha)) {
    throw new Error("The latest release tag does not point to an exact commit.");
  }

  const declared = release.target_commitish;
  if (isCommit(declared) ? declared !== object.sha : release.immutable !== true) {
    throw new Error("The latest stable release does not have a matching commit pin.");
  }
  return { version: tag.slice(1), commit: object.sha };
}

function installCommand({ version, commit }) {
  return String.raw`bash -c 'set -eu
  version=${version}
  commit=${commit}
  setup_dir=$(mktemp -d)
  trap "rm -rf -- \"\$setup_dir\"" EXIT
  git -C "$setup_dir" init -q
  git -C "$setup_dir" fetch --quiet --depth=1 --no-tags ${repository}.git "$commit"
  test "$(git -C "$setup_dir" rev-parse --verify "FETCH_HEAD^{commit}")" = "$commit"
  git -C "$setup_dir" -c core.hooksPath=/dev/null checkout --quiet --detach "$commit"
  jq -e --arg version "$version" ".id == \"io.github.micro23.micro-pandora\" and .version == \$version" "$setup_dir/manifest.json" > /dev/null
  "$setup_dir/scripts/setup.sh"'`;
}

async function refreshCommand(copy) {
  copyButton.disabled = true;
  if (copy) status.textContent = "Checking for the latest release…";
  try {
    const release = await latestInstallRelease();
    command.textContent = installCommand(release);
    summary.textContent = `View command · v${release.version}`;
    details.hidden = false;
    if (!copy) return;

    try {
      await navigator.clipboard.writeText(command.textContent);
      status.textContent = `Copied v${release.version}. Paste into your terminal.`;
    } catch {
      details.open = true;
      const selection = window.getSelection();
      if (selection) {
        const range = document.createRange();
        range.selectNodeContents(command);
        selection.removeAllRanges();
        selection.addRange(range);
      }
      status.textContent = "Copy the command shown below.";
    }
  } catch (error) {
    details.hidden = true;
    command.textContent = "";
    status.textContent = error.name === "TimeoutError" || error instanceof TypeError
      ? "Could not reach GitHub. Try again or open the install guide."
      : `${error.message} Try again or open the install guide.`;
  } finally {
    copyButton.disabled = false;
  }
}

copyButton.hidden = false;
copyButton.addEventListener("click", () => refreshCommand(true));
refreshCommand(false);
