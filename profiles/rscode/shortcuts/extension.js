// Local RSCode shortcuts for Hyprland.
const vscode = require("vscode");

async function stepTab(direction) {
  try {
    const group = vscode.window.tabGroups?.activeTabGroup;
    const tabs = group?.tabs;
    const index = tabs?.findIndex(tab => tab.isActive) ?? -1;
    if (index >= 0 && tabs.length > 1) {
      const tab = tabs[(index + direction + tabs.length) % tabs.length];
      if (vscode.TabInputText && tab.input instanceof vscode.TabInputText) {
        return await vscode.window.showTextDocument(tab.input.uri, {
          viewColumn: group.viewColumn,
          preview: tab.isPreview,
          preserveFocus: false
        });
      }
    }
  } catch {
    // Some port versions do not expose tab groups to extensions.
  }
  // The port may not expose tab groups or the target may be a non-text tab.
  // Use its registered recent-editor command in that case.
  const command = direction < 0
    ? "workbench.action.openPreviousRecentlyUsedEditorInGroup"
    : "workbench.action.openNextRecentlyUsedEditorInGroup";
  return vscode.commands.executeCommand(command);
}

function scrollLine(direction) {
  const editor = vscode.window.activeTextEditor;
  const visible = editor?.visibleRanges[0];
  if (!visible) return;
  const line = Math.max(0, Math.min(editor.document.lineCount - 1, visible.start.line + direction));
  const character = Math.min(visible.start.character, editor.document.lineAt(line).text.length);
  const position = new vscode.Position(line, character);
  editor.revealRange(new vscode.Range(position, position), vscode.TextEditorRevealType.AtTop);
}

function activate(context) {
  context.subscriptions.push(
    vscode.commands.registerCommand("localTools.previousTab", () => stepTab(-1)),
    vscode.commands.registerCommand("localTools.nextTab", () => stepTab(1)),
    vscode.commands.registerCommand("localTools.scrollUp", () => scrollLine(-1)),
    vscode.commands.registerCommand("localTools.scrollDown", () => scrollLine(1))
  );
}

module.exports = { activate };
