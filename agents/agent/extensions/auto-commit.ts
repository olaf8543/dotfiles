/**
 * Auto-Commit Extension
 *
 * Tracks files modified by the LLM during a turn (via write/edit tools)
 * and automatically git adds and commits them when the agent finishes.
 *
 * Only files explicitly written or edited are staged — never `git add -A`.
 * Deleted files are detected via `git status` at commit time.
 *
 * Generates commit messages via the current session's model for meaningful,
 * conventional-commit-style messages. Falls back to a mechanical message on error.
 */

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { complete } from "@earendil-works/pi-ai/compat";

/** Conventional-commit prefixes the LLM may choose from. */
const PREFIX_OPTIONS = [
	"feat",
	"fix",
	"docs",
	"style",
	"refactor",
	"perf",
	"test",
	"build",
	"ci",
	"chore",
	"revert",
];

const LLM_PROMPT = `You are a commit message generator. Given the staged git diff below, produce a concise, meaningful commit message.

Rules:
- Start with a conventional-commit style prefix from this list: ${PREFIX_OPTIONS.join(", ")}.
- The prefix should be lowercase, followed by a colon and a space, e.g. "feat: add login page".
- Keep the subject line under 72 characters.
- After the subject line, optionally add a brief description body (2-4 sentences) explaining what changed and why.
- Be specific about what was changed, not vague.
- If the diff is empty or trivial (whitespace-only, formatting only), use "chore:" or "style:" and keep it brief.

Output format:
\`\`\`
<subject line with prefix>

<optional body>
\`\`\`

Staged diff:
`;

/**
 * Stage tracked files and any deletions, then commit.
 * Only adds files that actually changed — never `git add -A`.
 */
const commitTurn = async (pi: ExtensionAPI, ctx: { ui?: { notify: (msg: string, type: string) => void }; modelRegistry?: any; model?: any }) => {
	if (trackedFiles.size === 0) {
		return;
	}

	// Check if we're in a git repo
	const { stdout: status, code: statusCode } = await pi.exec("git", ["status", "--porcelain"]);
	if (statusCode !== 0) {
		trackedFiles.clear();
		return; // Not a git repo, skip
	}

	// Collect files to stage: tracked modifications + any deletions
	const toAdd = new Set(trackedFiles);

	// Also pick up deleted files that the agent may have removed via bash
	for (const line of status.trim().split("\n")) {
		if (!line) continue;
		const statusFlag = line.slice(0, 2);
		// D = deleted (index), or ? = untracked (skip)
		if (statusFlag.includes("D") || statusFlag.includes("R")) {
			const filePath = line.slice(3);
			toAdd.add(filePath);
		}
	}

	if (toAdd.size === 0) {
		trackedFiles.clear();
		return;
	}

	// Stage each file individually (never git add -A)
	for (const file of toAdd) {
		pi.exec("git", ["add", file]).catch(() => {
			// File may have been deleted or path changed — ignore failures
		});
	}

	// Wait a moment for staging to complete
	await new Promise((r) => setTimeout(r, 100));

	// Get the staged diff
	const { stdout: diff, code: diffCode } = await pi.exec("git", ["diff", "--staged", "--"]);
	const hasDiff = diffCode === 0 && diff.trim().length > 0;

	// Try to generate a commit message via the LLM
	let msg = "";
	let body = "";

	if (hasDiff) {
		// Truncate very large diffs to avoid context limits
		const maxDiffBytes = 60_000;
		const truncatedDiff =
			diff.length > maxDiffBytes
				? diff.slice(0, maxDiffBytes) +
					`\n\n[Diff truncated: ${diff.length - maxDiffBytes} bytes omitted]\n`
				: diff;

		const diffContent = `${LLM_PROMPT}\n${truncatedDiff}`;

		try {
			// Use the current session's model
			const model = ctx.model;

			if (model && ctx.modelRegistry) {
				const auth = await ctx.modelRegistry.getApiKeyAndHeaders(model);
				if (auth?.ok && auth.apiKey) {
					const response = await complete(
						model,
						{
							messages: [
								{
									role: "user",
									content: [{ type: "text", text: diffContent }],
								},
							],
						},
						{ apiKey: auth.apiKey, headers: auth.headers, env: auth.env },
					);

					// Extract the commit message from the response
					const rawContent = response.content
						.filter((c): c is { type: "text"; text: string } => c.type === "text")
						.map((c) => c.text)
						.join("\n")
						.trim();

					// Try to extract content from markdown code blocks
					let extracted = rawContent;
					const codeBlockMatch = rawContent.match(/```[\s\S]*?```/);
					if (codeBlockMatch) {
						extracted = codeBlockMatch[0].slice(3, -3).trim();
					}

					// Split into subject and body
					const lines = extracted.split("\n").map((l) => l.trim()).filter(Boolean);
					if (lines.length > 0) {
						msg = lines[0];
						if (lines.length > 1) {
							body = lines.slice(1).join("\n").trim();
						}
					}

					if (!msg) {
						throw new Error("LLM returned empty subject line");
					}
				} else {
					throw new Error("No API key available");
				}
			} else {
				throw new Error("Model not available");
			}
		} catch (err) {
			// LLM call failed — fall back to mechanical message
			console.warn(`[auto-commit] LLM commit message failed: ${err instanceof Error ? err.message : String(err)}`);
			ctx.ui?.notify("[auto-commit] LLM message generation failed, using fallback", "warning");
		}
	}

	// Fallback: mechanical message
	if (!msg) {
		const fileNames = Array.from(toAdd)
			.map((f) => f.split("/").pop() || f)
			.join(", ");
		const timestamp = new Date().toISOString().replace(/T/, " ").slice(0, 19);
		msg = `auto-commit: ${fileNames} (${timestamp})`;
	}

	// Build the commit command
	const commitArgs = ["commit", "-m", msg];
	if (body) {
		commitArgs.push("-m", body); // git commit -m "subject" -m "body"
	}

	const { code: commitCode, stderr: commitErr } = await pi.exec("git", commitArgs);

	if (commitCode !== 0) {
		// Commit may fail if nothing to commit (e.g. .gitignore changes)
		// or if there are merge conflicts — don't crash the extension
		console.warn(`[auto-commit] git commit failed: ${commitErr?.trim()}`);
	}

	trackedFiles.clear();
};

// Files modified by the LLM in the current turn
const trackedFiles = new Set<string>();

export default function (pi: ExtensionAPI) {
	// Track file writes and edits during a turn
	pi.on("tool_call", async (event, ctx) => {
		if (event.toolName === "write" || event.toolName === "edit") {
			const path = (event.input as { path?: string }).path;
			if (path) {
				trackedFiles.add(path);
			}
		}
	});

	// Commit when the agent finishes processing a user message
	pi.on("agent_end", async (_event, ctx) => {
		await commitTurn(pi, {
			ui: ctx.ui,
			modelRegistry: ctx.modelRegistry,
			model: ctx.model,
		});
	});

	// Clean up on session changes (new session, resume, fork, etc.)
	pi.on("session_shutdown", async () => {
		trackedFiles.clear();
	});
}
