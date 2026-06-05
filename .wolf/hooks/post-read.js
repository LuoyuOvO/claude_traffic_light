import * as path from "node:path";
import { getWolfDir, ensureWolfDir, readJSON, writeJSON, findAnatomyEntryForPath, estimateTokens, readStdin, normalizePath } from "./shared.js";
async function main() {
    ensureWolfDir();
    const wolfDir = getWolfDir();
    const hooksDir = path.join(wolfDir, "hooks");
    const sessionFile = path.join(hooksDir, "_session.json");
    const raw = await readStdin();
    let input;
    try {
        input = JSON.parse(raw);
    }
    catch {
        process.exit(0);
        return;
    }
    const filePath = input.tool_input?.file_path ?? input.tool_input?.path ?? "";
    const parsedOutput = parseToolOutput(input.tool_output);
    const content = parsedOutput.content ?? "";
    if (!filePath) {
        process.exit(0);
        return;
    }
    const normalizedFile = normalizePath(filePath);
    // Skip tracking for .wolf/ internal files — consistent with pre-read
    const projectDir = normalizePath(process.env.CLAUDE_PROJECT_DIR || input.cwd || process.cwd());
    const relToProject = normalizedFile.startsWith(projectDir)
        ? normalizedFile.slice(projectDir.length).replace(/^\//, "")
        : "";
    if (relToProject.startsWith(".wolf/") || relToProject.startsWith(".wolf\\")) {
        process.exit(0);
        return;
    }
    const ext = path.extname(filePath).toLowerCase();
    const codeExts = new Set([".ts", ".js", ".tsx", ".jsx", ".py", ".rs", ".go", ".java", ".c", ".cpp", ".css", ".json", ".yaml", ".yml"]);
    const proseExts = new Set([".md", ".txt", ".rst"]);
    const type = codeExts.has(ext) ? "code" : proseExts.has(ext) ? "prose" : "mixed";
    let tokens = content ? estimateTokens(content, type) : 0;
    // Fallback: if tool_output had no content, use anatomy token estimate
    const anatomyMatch = findAnatomyMatch(wolfDir, normalizedFile);
    if (tokens === 0 && anatomyMatch) {
        tokens = anatomyMatch.tokens;
    }
    const session = readJSON(sessionFile, { files_read: {} });
    const model = input.model || session.model || "unknown";
    session.model = model;
    if (session.files_read[normalizedFile]) {
        session.files_read[normalizedFile].tokens = tokens;
        session.files_read[normalizedFile].model = model;
    }
    else {
        session.files_read[normalizedFile] = {
            count: 1,
            tokens,
            first_read: new Date().toISOString(),
            model,
        };
    }
    writeJSON(sessionFile, session);
    if (isCursorHook(input) && anatomyMatch) {
        process.stdout.write(JSON.stringify({
            additional_context: `OpenWolf anatomy: ${path.basename(normalizedFile)} — ${anatomyMatch.description || "No description"} (~${anatomyMatch.tokens} tok)`,
        }));
    }
    process.exit(0);
}
function parseToolOutput(output) {
    if (!output)
        return {};
    if (typeof output === "object")
        return output;
    try {
        const parsed = JSON.parse(output);
        return { content: parsed.content ?? parsed.text ?? parsed.output ?? "" };
    }
    catch {
        return { content: output };
    }
}
function findAnatomyMatch(wolfDir, normalizedFile) {
    return findAnatomyEntryForPath(wolfDir, normalizedFile);
}
function isCursorHook(input) {
    return Boolean(input.cursor_version || input.hook_event_name === "postToolUse");
}
main().catch(() => process.exit(0));
//# sourceMappingURL=post-read.js.map