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
  const ranges = editor?.visibleRanges;
  if (!ranges?.length) {
    console.warn("RSCode Shortcuts: no active editor viewport");
    return;
  }
  const edge = direction < 0 ? ranges[0].start : ranges[ranges.length - 1].end;
  const line = edge.line + direction;
  if (line < 0 || line >= editor.document.lineCount) return;
  // Reveal just outside the viewport. AtTop can be a no-op in RSCode
  // because its sticky-scroll padding is included in the target position.
  const character = Math.min(ranges[0].start.character, editor.document.lineAt(line).text.length);
  const position = new vscode.Position(line, character);
  editor.revealRange(new vscode.Range(position, position), vscode.TextEditorRevealType.Default);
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
