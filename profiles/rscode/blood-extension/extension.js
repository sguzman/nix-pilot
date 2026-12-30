"use strict";
const vscode = require("vscode");
const { spawn } = require("node:child_process");
const path = require("node:path");
const fs = require("node:fs");
const { encode, Decoder } = require("./protocol");

function position(p) {
  return new vscode.Position(p.line, p.character);
}
function range(r) {
  return new vscode.Range(position(r.start), position(r.end));
}
function location(item) {
  if (item.targetUri) {
    return new vscode.Location(vscode.Uri.parse(item.targetUri), range(item.targetSelectionRange || item.targetRange));
  }
  return new vscode.Location(vscode.Uri.parse(item.uri), range(item.range));
}
function symbolKind(kind) {
  return Number.isInteger(kind) && kind >= 1 && kind <= 26 ? kind - 1 : vscode.SymbolKind.Function;
}
function documentSymbol(item) {
  const symbol = new vscode.DocumentSymbol(item.name, item.detail || "", symbolKind(item.kind),
    range(item.range), range(item.selectionRange || item.range));
  symbol.children = (item.children || []).map(documentSymbol);
  return symbol;
}
function isSource(doc) {
  return doc.languageId === "blood" && doc.uri.scheme === "file" &&
    !["package.blood", "workspace.blood"].includes(path.basename(doc.fileName));
}
function rootFor(doc) {
  let directory = path.dirname(doc.fileName);
  while (true) {
    if (fs.existsSync(path.join(directory, "package.blood"))) return directory;
    const parent = path.dirname(directory);
    if (parent === directory) break;
    directory = parent;
  }
  return vscode.workspace.getWorkspaceFolder(doc.uri)?.uri.fsPath || path.dirname(doc.fileName);
}

class Server {
  constructor(root, diagnostics, output) {
    this.root = root;
    this.diagnostics = diagnostics;
    this.output = output;
    this.documents = new Map();
    this.pending = new Map();
    this.nextId = 0;
    this.ready = false;
    this.closed = false;
    const binary = vscode.workspace.getConfiguration("blood", vscode.Uri.file(root)).get("server.path", "blood");
    this.child = spawn(binary, ["lsp"], { cwd: root, stdio: ["pipe", "pipe", "pipe"] });
    const decoder = new Decoder(message => this.receive(message));
    this.child.stdout.on("data", data => {
      try { decoder.push(data); }
      catch (error) { this.fail(error); this.child.kill(); }
    });
    this.child.stderr.on("data", data => output.append(data.toString()));
    this.child.stdin.on("error", error => this.fail(error));
    this.child.on("error", error => this.fail(error));
    this.child.on("exit", (code, signal) => {
      if (!this.closed) this.fail(new Error(`Blood server exited (${code ?? signal})`));
    });
    this.initialized = this.request("initialize", {
      processId: process.pid,
      rootUri: vscode.Uri.file(root).toString(),
      capabilities: {
        textDocument: {
          synchronization: { didSave: true },
          publishDiagnostics: {},
          hover: { contentFormat: ["markdown", "plaintext"] },
          definition: { linkSupport: true }
        }
      }
    }).then(() => {
      if (this.closed) return false;
      this.notify("initialized", {});
      this.ready = true;
      for (const doc of this.documents.values()) this.sendOpen(doc);
      return true;
    }).catch(error => { this.fail(error); return false; });
  }

  send(message) {
    if (!this.closed && this.child.stdin.writable) {
      this.child.stdin.write(encode({ jsonrpc: "2.0", ...message }));
    }
  }
  notify(method, params) { this.send({ method, params }); }
  request(method, params) {
    if (this.closed) return Promise.reject(new Error("Blood server is closed"));
    const id = ++this.nextId;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        this.notify("$/cancelRequest", { id });
        reject(new Error(`Blood request timed out: ${method}`));
      }, 15000);
      this.pending.set(id, { resolve, reject, timer });
      this.send({ id, method, params });
    });
  }
  receive(message) {
    if (message.method) {
      if (message.id !== undefined) {
        if (message.method === "workspace/configuration") {
          this.send({ id: message.id, result: (message.params?.items || []).map(() => null) });
        } else {
          this.send({ id: message.id, error: { code: -32601, message: "Method not supported" } });
        }
      } else if (message.method === "textDocument/publishDiagnostics") {
        const { uri, diagnostics } = message.params;
        const items = (diagnostics || []).map(d => {
          const severity = [undefined, vscode.DiagnosticSeverity.Error, vscode.DiagnosticSeverity.Warning,
            vscode.DiagnosticSeverity.Information, vscode.DiagnosticSeverity.Hint][d.severity] ?? vscode.DiagnosticSeverity.Error;
          const item = new vscode.Diagnostic(range(d.range), d.message, severity);
          item.source = d.source || "blood";
          if (d.code !== undefined) item.code = d.code;
          return item;
        });
        this.diagnostics.set(vscode.Uri.parse(uri), items);
      }
      return;
    }
    const pending = this.pending.get(message.id);
    if (!pending) return;
    clearTimeout(pending.timer);
    this.pending.delete(message.id);
    if (message.error) pending.reject(new Error(message.error.message));
    else pending.resolve(message.result);
  }
  sendOpen(doc) {
    this.notify("textDocument/didOpen", { textDocument: {
      uri: doc.uri.toString(), languageId: "blood", version: doc.version, text: doc.getText()
    } });
  }
  open(doc) {
    const key = doc.uri.toString();
    if (this.documents.has(key)) return;
    this.documents.set(key, doc);
    if (this.ready) this.sendOpen(doc);
  }
  change(doc) {
    if (this.ready && this.documents.has(doc.uri.toString())) {
      this.notify("textDocument/didChange", {
        textDocument: { uri: doc.uri.toString(), version: doc.version },
        contentChanges: [{ text: doc.getText() }]
      });
    }
  }
  save(doc) {
    if (this.ready && this.documents.has(doc.uri.toString())) {
      this.notify("textDocument/didSave", { textDocument: { uri: doc.uri.toString() } });
    }
  }
  close(doc) {
    if (!this.documents.delete(doc.uri.toString())) return;
    if (this.ready) this.notify("textDocument/didClose", { textDocument: { uri: doc.uri.toString() } });
    this.diagnostics.delete(doc.uri);
  }
  fail(error) {
    if (this.closed) return;
    this.output.appendLine(`Blood language server: ${error.message}`);
    this.stop();
  }
  stop() {
    if (this.closed) return;
    if (this.ready) {
      this.send({ id: ++this.nextId, method: "shutdown", params: null });
      this.notify("exit", null);
    }
    this.closed = true;
    this.ready = false;
    for (const pending of this.pending.values()) {
      clearTimeout(pending.timer);
      pending.reject(new Error("Blood server stopped"));
    }
    this.pending.clear();
    for (const doc of this.documents.values()) this.diagnostics.delete(doc.uri);
    const child = this.child;
    const timer = setTimeout(() => child.kill(), 1000);
    timer.unref();
  }
}

function activate(context) {
  const diagnostics = vscode.languages.createDiagnosticCollection("blood");
  const output = vscode.window.createOutputChannel("Blood");
  const servers = new Map();
  function server(doc) {
    const root = rootFor(doc);
    let instance = servers.get(root);
    if (!instance || instance.closed) {
      instance = new Server(root, diagnostics, output);
      servers.set(root, instance);
    }
    return instance;
  }
  function open(doc) { if (isSource(doc)) server(doc).open(doc); }
  for (const doc of vscode.workspace.textDocuments) open(doc);
  const selector = { language: "blood", scheme: "file" };
  async function requestFor(doc, method, extra = {}) {
    if (!isSource(doc)) return null;
    const instance = servers.get(rootFor(doc));
    if (!instance || !(await instance.initialized) || !instance.ready) return null;
    try {
      return await instance.request(method, { textDocument: { uri: doc.uri.toString() }, ...extra });
    } catch (error) {
      output.appendLine(`Blood request: ${error.message}`);
      return null;
    }
  }
  function query(doc, pos, method) {
    return requestFor(doc, method, { position: { line: pos.line, character: pos.character } });
  }
  function debugPackage() {
    const doc = vscode.window.activeTextEditor?.document;
    if (!doc || !isSource(doc) || !fs.existsSync(path.join(rootFor(doc), "package.blood"))) {
      vscode.window.showErrorMessage("Open a Blood source file inside a package to debug.");
      return undefined;
    }
    return rootFor(doc);
  }
  function restart() {
    for (const instance of servers.values()) instance.stop();
    servers.clear();
    for (const doc of vscode.workspace.textDocuments) open(doc);
    output.appendLine("Blood language servers restarted.");
  }
  context.subscriptions.push(diagnostics, output,
    { dispose() { for (const instance of servers.values()) instance.stop(); } },
    vscode.commands.registerCommand("blood.restartServer", restart),
    vscode.commands.registerCommand("blood.packageDirectory", debugPackage),
    vscode.commands.registerCommand("blood.debugBinary", () => {
      const root = debugPackage();
      return root ? path.join(root, "build", "main") : undefined;
    }),
    vscode.commands.registerCommand("blood.showServerLog", () => output.show(true)),
    vscode.workspace.onDidOpenTextDocument(open),
    vscode.workspace.onDidChangeTextDocument(e => {
      if (isSource(e.document)) servers.get(rootFor(e.document))?.change(e.document);
    }),
    vscode.workspace.onDidSaveTextDocument(doc => {
      if (isSource(doc)) servers.get(rootFor(doc))?.save(doc);
    }),
    vscode.workspace.onDidCloseTextDocument(doc => {
      if (isSource(doc)) servers.get(rootFor(doc))?.close(doc);
    }),
    vscode.languages.registerHoverProvider(selector, {
      async provideHover(doc, pos) {
        const result = await query(doc, pos, "textDocument/hover");
        if (!result?.contents) return null;
        const parts = Array.isArray(result.contents) ? result.contents : [result.contents];
        const markdown = new vscode.MarkdownString();
        for (const part of parts) {
          if (typeof part === "string") markdown.appendMarkdown(part + "\n\n");
          else if (part.language) markdown.appendCodeblock(part.value, part.language);
          else if (part.kind === "plaintext") markdown.appendText(part.value);
          else if (part.value) markdown.appendMarkdown(part.value + "\n\n");
        }
        return new vscode.Hover(markdown, result.range ? range(result.range) : undefined);
      }
    }),
    vscode.languages.registerDocumentSymbolProvider(selector, {
      async provideDocumentSymbols(doc) {
        const result = await requestFor(doc, "textDocument/documentSymbol");
        return (result || []).map(documentSymbol);
      }
    }),
    vscode.languages.registerFoldingRangeProvider(selector, {
      async provideFoldingRanges(doc) {
        const result = await requestFor(doc, "textDocument/foldingRange");
        return (result || []).map(item => {
          const kinds = { comment: vscode.FoldingRangeKind.Comment, imports: vscode.FoldingRangeKind.Imports,
            region: vscode.FoldingRangeKind.Region };
          return new vscode.FoldingRange(item.startLine, item.endLine, kinds[item.kind]);
        });
      }
    }),
    vscode.languages.registerWorkspaceSymbolProvider({
      async provideWorkspaceSymbols(queryText) {
        const results = await Promise.all([...servers.values()].filter(s => s.ready).map(async server => {
          try { return await server.request("workspace/symbol", { query: queryText }); }
          catch (error) { output.appendLine(`Blood symbols: ${error.message}`); return []; }
        }));
        return results.flat().map(item => new vscode.SymbolInformation(
          item.name, symbolKind(item.kind), item.containerName || "", location(item.location)));
      }
    }),
    vscode.languages.registerDefinitionProvider(selector, {
      async provideDefinition(doc, pos) {
        const result = await query(doc, pos, "textDocument/definition");
        if (!result) return null;
        return (Array.isArray(result) ? result : [result]).map(location);
      }
    })
  );
}
module.exports = { activate };
