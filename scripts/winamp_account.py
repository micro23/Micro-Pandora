"""Use native Pandora account controls in both Winamp preview targets."""
import json
from pathlib import Path


def stage(tv, patch, phone):
    source = Path("qml-1.1.1/winamp/Catalog.js").read_text()
    catalog = json.loads(source.split("=", 1)[1])
    names, colors = [], []
    for row in catalog:
        names.append(json.dumps(row[0], ensure_ascii=False))
        fields = [row[i].lstrip("#") for i in (15,3,9,10,13,14,11,12)]
        if not all(len(s) == 6 and int(s,16) >= 0 for s in fields):
            raise ValueError("Unexpected skin palette")
        colors.append("{" + ",".join("0xff"+s for s in fields) + "}")
    helper = Path("scripts/WinampAccount.java").read_text()
    (tv/"WinampAccount.java").write_text(helper.replace("/*names*/", ",".join(names))
                                         .replace("/*colors*/", ",\n".join(colors)))
    player = (tv/"Player.java").read_text()

    def block(start, end):
        first = player.index(start)
        return player[first:player.index(end,first)]

    patch("Player.java",
          ("  LinearLayout root, body;", "  LinearLayout root, body;\n  WinampAccount account;"),
          (block("    root.setPadding(dp(44)", "    stack = new FrameLayout(this);"),
           "    body = account = new WinampAccount(this);\n"),
          ("    body.removeAllViews();", "    body.removeAllViews();\n    account.refresh();"),
          ("    else state.setText(msg);", """    else {
      state.setText(msg);
      state.setVisibility(TextUtils.isEmpty(msg) ? View.GONE : View.VISIBLE);
    }"""),
          ("    t.setTextColor(color);", "    t.setTextColor(account.ink);"),
          (block("    GradientDrawable d = bg(focused", "  }\n\n  Button button("),
           "    account.style((TextView)v,focused);\n"),
          ("    e.setHint(hint);", """    e.getLayoutParams().height=ViewGroup.LayoutParams.WRAP_CONTENT;
    e.setHint(hint);"""),
          (block("    LinearLayout intro = add(body", '    label(form, "Email"'),
           """    LinearLayout form = add(body,box(true),-1,-2,0);
    TextView head=label(form,"PANDORA",17,WHITE);
    head.setTypeface(Typeface.DEFAULT_BOLD);
    head.setTextColor(account.selectedInk);
    head.setBackgroundColor(account.selection);
    head.setPadding(dp(10),dp(4),dp(10),dp(4));
    gap(form,10);
"""),
          ("    remember.setChecked(true);", """    remember.setChecked(true);
    remember.jumpDrawablesToCurrentState();"""),
          ("    remember.setTextColor(WHITE);", """    remember.setOnFocusChangeListener((v,f) -> style(v,f));
    style(remember,false);
    email.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_ACTION_NEXT);"""),
          ('    gap(form, 9);\n    button(form, "Check connection", this::check);', '''    gap(body,20);
    LinearLayout tools = add(body,box(true),-1,-2,0);
    label(tools,"Keep me signed in stores your login in Android’s secure storage on this device.",14,MUTED);
    gap(tools,14);
    button(tools, "Check connection", this::check);'''),
          (block("    email.requestFocus();\n    gap(form, 9);", '    status("Use Select'),
           block("    email.requestFocus();\n    gap(form, 9);", '    status("Use Select').replace("(form,", "(tools,")),
          ('    status("Use Select to open the keyboard.");','    status("");'),
          ('    button(body, "App updates", () -> updates.check(true));\n', ''))
    if phone:
        patch("Player.java",
              ("WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN",
               "Build.VERSION.SDK_INT>=30 ? WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE : WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN"))
