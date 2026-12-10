"""Check the public Pandora landing page without signing in or recording its contents."""
from html.parser import HTMLParser
import os
import subprocess
import tempfile


class LandingPage(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hidden_tag = None
        self.text = []
        self.login_link = False
        self.in_title = False
        self.title = ""

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "title":
            self.in_title = True
        if tag in ("script", "style", "noscript"):
            self.hidden_tag = tag
        if tag == "a":
            href = attrs.get("href") or ""
            self.login_link |= href.split("?", 1)[0].rstrip("/").endswith(("/login", "/signin"))

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False
        if self.hidden_tag == tag:
            self.hidden_tag = None

    def handle_data(self, data):
        if self.in_title:
            self.title += data
        if not self.hidden_tag:
            self.text.append(data.lower())


with tempfile.TemporaryDirectory() as profile:
    try:
        result = subprocess.run(["google-chrome-stable", "--headless=new", "--disable-dev-shm-usage",
                             "--no-first-run", "--no-default-browser-check", "--user-data-dir=" + profile,
                             "--dump-dom", "--virtual-time-budget=8000", "https://www.pandora.com/"],
                            capture_output=True, timeout=45)
    except subprocess.TimeoutExpired:
        print("Public Pandora landing page did not finish loading within 45 seconds.")
        raise SystemExit(0)
    parser = LandingPage()
    parser.feed(result.stdout.decode("utf-8", "replace"))
    labels = " ".join(" ".join(parser.text).split())
    if parser.login_link or ("pandora" in labels and any(s in labels for s in ("log in", "sign in"))):
        outcome = "Public Pandora page offered login in sandboxed Chrome. No listener sign-in attempted."
    elif any(s in labels for s in ("outside of the united states", "outside the united states",
                                   "not available in your country", "not available in your region",
                                   "not available in this country", "not available in this region")):
        outcome = "Pandora displayed its geographic availability page to this runner."
    elif any(s in labels for s in ("captcha", "verify you are human", "checking your browser", "access denied")):
        outcome = "Pandora returned an access check to the CI browser."
    elif any(s in labels for s in ("trouble loading pandora", "requires javascript to function")):
        outcome = "Pandora served its public page but the player reported a loading problem on the CI browser."
    elif any(s in labels for s in ("this site can’t be reached", "this site can’t provide", "this site cannot be reached")):
        outcome = "The CI browser could not reach Pandora."
    else:
        outcome = f"Login controls could not be verified on the public landing page (browser exit {result.returncode})."
    print(outcome)
    print("Public page title:", " ".join(parser.title.split())[:120])
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
        out.write("**Unauthenticated Pandora landing page**  \n" + outcome + "\n")
