/* Drives a Roblox Studio on this computer through the MCP server that comes with Studio (StudioMCP.exe).
   Used for automated play tests. It only talks to the local Studio: nothing is published or uploaded.

     node tools/studio/studio.mjs tools                       list the tools Studio offers
     node tools/studio/studio.mjs schema <tool>               show what a tool expects
     node tools/studio/studio.mjs call <tool> '<json>'        call one tool
     node tools/studio/studio.mjs run <file.json>             call several: [{ "tool": ..., "args": {...}, "save": "x.png", "wait": 2 }]
     node tools/studio/studio.mjs do <step> <step> ...        a play test written as short steps:
         play  stop  wait:3  shot:name  console  buttons
         click:Home.Play              the visible button whose path ends like this
         mouse:x,y[,left|right[,ms]]  move there and press (interface coordinates, top bar left out)
         drag:x1,y1,x2,y2             press, move, let go
         key:W[,ms]                   press a key, or hold it that long
         server:<luau>  client:<luau>  or  server:@file.luau
   Pictures in an answer are written to build/studio/. "studio_id" may be left out: the first open Studio is used, or the one
   whose file name contains STUDIO_FILE. Studio looks for this server every few seconds, so a call can take that long to start. */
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
let studio;
async function findStudio(seconds = 25) {
	const until = Date.now() + seconds * 1000;
	while (!studio) {
		const answer = await ask("tools/call", { name: "list_roblox_studios", arguments: {} }, 30);
		const text = (answer.content || []).map((part) => part.text || "").join("");
		let list = [];
		try { list = JSON.parse(text).studios || []; } catch { /* still starting */ }
		studio = list.find((s) => (s.file || s.name || "").includes(process.env.STUDIO_FILE || ""))?.id;
		if (studio) break;
		if (Date.now() > until) throw new Error("no open Studio has connected; is a place open and the MCP server switched on in its Assistant settings?");
		await new Promise((r) => setTimeout(r, 500));
	}
	return studio;
}
async function use(tool, args = {}) {
	if (tool !== "list_roblox_studios" && !args.studio_id) args = { ...args, studio_id: await findStudio() };
	return ask("tools/call", { name: tool, arguments: args });
}
// Lists the buttons that can be seen, with the middle of each
const BUTTONS = `
local list, paths, places = {}, {}, {}
local gui = game:GetService("Players").LocalPlayer.PlayerGui
for _, g in gui:GetDescendants() do
	if g:IsA("GuiButton") and g.Visible and g.AbsoluteSize.X > 4 then
		local shown, above = true, g.Parent
		while above and above:IsA("GuiObject") do shown = shown and above.Visible above = above.Parent end
		if shown and not (above and above:IsA("ScreenGui") and not above.Enabled) then
			local path = g:GetFullName():sub(#gui:GetFullName() + 2)
			local middle = g.AbsolutePosition + g.AbsoluteSize / 2
			table.insert(paths, path)
			table.insert(places, math.round(middle.X) .. "," .. math.round(middle.Y))
			table.insert(list, path .. "  " .. places[#places] .. "  size " .. math.round(g.AbsoluteSize.X) .. "x" .. math.round(g.AbsoluteSize.Y))
		end
	end
end
`;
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
		show(await use(name, JSON.parse(json || "{}")));
	} else if (mode === "run") {
		for (const step of JSON.parse(fs.readFileSync(name, "utf8"))) {
			console.log(`--- ${step.tool || "wait"} ${step.note || ""}`);
			if (step.tool) show(await use(step.tool, step.args), step.save);
			if (step.wait) await new Promise((r) => setTimeout(r, step.wait * 1000));
		}
	} else if (mode === "do") {
		const lua = (where, code) => use("execute_luau", { datamodel_type: where, timeout: 40, code: code.startsWith("@") ? fs.readFileSync(code.slice(1), "utf8") : code });
		const mouse = (actions) => use("user_mouse_input", { datamodel_type: "Client", actions });
		const pause = (ms) => ({ action: "wait", wait_time_ms: Math.max(1, Math.round(ms)) });
		for (const step of process.argv.slice(3)) {
			const at = step.indexOf(":");
			const [what, rest] = at < 0 ? [step, ""] : [step.slice(0, at), step.slice(at + 1)];
			const parts = rest.split(",");
			if (what === "wait") await new Promise((r) => setTimeout(r, Number(rest) * 1000));
			else if (what === "play" || what === "stop") show(await use("start_stop_play", { is_start: what === "play" }));
			else if (what === "shot") show(await use("screen_capture", { datamodel_type: "Client", capture_id: rest || "shot" }), `${rest || "shot"}.png`);
			else if (what === "console") show(await use("get_console_output"));
			else if (what === "server" || what === "client") show(await lua(what === "server" ? "Server" : "Client", rest));
			else if (what === "buttons") show(await lua("Client", BUTTONS + "return table.concat(list, '\\n')"));
			else if (what === "click") {
				const found = await lua("Client", BUTTONS + `for i, path in paths do if path:sub(-${rest.length}) == ${JSON.stringify(rest)} then return places[i] end end return 'none'`);
				const place = /(-?[\d.]+),(-?[\d.]+)/.exec((found.content || []).map((part) => part.text || "").join(""));
				if (!place) { console.log(`click ${rest}: no such button on the screen`); process.exitCode = 1; continue; }
				const [x, y] = [Math.round(place[1]), Math.round(place[2])];
				await mouse([{ action: "moveTo", x, y }, pause(120), { action: "mouseButtonDown", mouse_button: "left" }, pause(70), { action: "mouseButtonUp", mouse_button: "left" }]);
				console.log(`click ${rest} at ${x},${y}`);
			} else if (what === "mouse") {
				const [x, y, button = "left", ms = 60] = parts;
				await mouse([{ action: "moveTo", x: Number(x), y: Number(y) }, { action: "mouseButtonDown", mouse_button: button }, pause(ms), { action: "mouseButtonUp", mouse_button: button }]);
			} else if (what === "drag") {
				const [x1, y1, x2, y2] = parts.map(Number);
				await mouse([{ action: "moveTo", x: x1, y: y1 }, { action: "mouseButtonDown", mouse_button: "left" }, pause(40), { action: "moveTo", x: (x1 + x2) / 2, y: (y1 + y2) / 2 }, pause(40), { action: "moveTo", x: x2, y: y2 }, pause(40), { action: "mouseButtonUp", mouse_button: "left" }]);
			} else if (what === "key") {
				const [key, ms = 60] = parts;
				await use("user_keyboard_input", { datamodel_type: "Client", actions: [{ action: "keyDown", key_code: key }, pause(ms), { action: "keyUp", key_code: key }] });
			} else console.log(`unknown step ${step}`);
		}
	} else console.log("tools | schema <tool> | call <tool> '<json>' | run <file.json> | do <steps>");
} catch (problem) {
	console.error(String(problem.message || problem));
	process.exitCode = 1;
}
child.stdin.end();
setTimeout(() => { child.kill(); process.exit(); }, 300);
