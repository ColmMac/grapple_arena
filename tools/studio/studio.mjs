/* Drives a Roblox Studio on this computer through the MCP server that comes with Studio (StudioMCP.exe).
   Used for automated play tests. It only talks to the local Studio: nothing is published or uploaded.

     node tools/studio/studio.mjs tools                       list the tools Studio offers
     node tools/studio/studio.mjs schema <tool>               show what a tool expects
     node tools/studio/studio.mjs call <tool> '<json>'        call one tool
     node tools/studio/studio.mjs run <file.json>             call several: [{ "tool": ..., "args": {...}, "save": "x.png", "wait": 2 }]
   Pictures in an answer are written to build/studio/. */
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const launcher = process.env.STUDIO_MCP || path.join(process.env.LOCALAPPDATA || "", "Roblox", "mcp.bat");
const OUT = "build/studio";
const child = spawn("cmd.exe", ["/c", launcher], { stdio: ["pipe", "pipe", "pipe"], windowsHide: true });
child.stderr.on("data", (d) => process.env.STUDIO_DEBUG && process.stderr.write(d));
let buffer = "";
let nextId = 1;
const waiting = new Map();
child.stdout.on("data", (chunk) => {
	buffer += chunk;
	let at;
	while ((at = buffer.indexOf("\n")) >= 0) {
		const line = buffer.slice(0, at).trim();
		buffer = buffer.slice(at + 1);
		if (!line) continue;
		let message;
		try { message = JSON.parse(line); } catch { continue; }
		const job = waiting.get(message.id);
		if (job) {
			waiting.delete(message.id);
			message.error ? job.reject(new Error(JSON.stringify(message.error))) : job.resolve(message.result);
		}
	}
});
const post = (message) => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
function ask(method, params, seconds = 180) {
	const id = nextId++;
	return new Promise((resolve, reject) => {
		const timer = setTimeout(() => { waiting.delete(id); reject(new Error(`${method}: no answer after ${seconds} s`)); }, seconds * 1000);
		waiting.set(id, { resolve: (v) => { clearTimeout(timer); resolve(v); }, reject: (e) => { clearTimeout(timer); reject(e); } });
		post({ id, method, params });
	});
}
let shots = 0;
function show(result, save) {
	for (const part of result.content || []) {
		if (part.type === "text") console.log(part.text);
		else if (part.type === "image") {
			fs.mkdirSync(OUT, { recursive: true });
			const file = path.join(OUT, save || `shot-${Date.now()}-${++shots}.${(part.mimeType || "image/png").split("/")[1]}`);
			fs.writeFileSync(file, Buffer.from(part.data, "base64"));
			console.log(`[picture] ${file}`);
		}
	}
	if (result.isError) process.exitCode = 1;
}
const [mode, name, json] = process.argv.slice(2);
try {
	await ask("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "grapple-arena-tests", version: "1" } }, 40);
	post({ method: "notifications/initialized" });
	if (mode === "tools" || mode === "schema") {
		const { tools } = await ask("tools/list", {});
		for (const tool of tools) {
			if (mode === "tools") console.log(tool.name);
			else if (tool.name === name) console.log(tool.description + "\n" + JSON.stringify(tool.inputSchema, null, 1));
		}
	} else if (mode === "call") {
		show(await ask("tools/call", { name, arguments: JSON.parse(json || "{}") }));
	} else if (mode === "run") {
		for (const step of JSON.parse(fs.readFileSync(name, "utf8"))) {
			console.log(`--- ${step.tool || "wait"} ${step.note || ""}`);
			if (step.tool) show(await ask("tools/call", { name: step.tool, arguments: step.args || {} }), step.save);
			if (step.wait) await new Promise((r) => setTimeout(r, step.wait * 1000));
		}
	} else console.log("tools | schema <tool> | call <tool> '<json>' | run <file.json>");
} catch (problem) {
	console.error(String(problem.message || problem));
	process.exitCode = 1;
}
child.stdin.end();
setTimeout(() => { child.kill(); process.exit(); }, 300);
