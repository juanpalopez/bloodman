// Cloudflare Computer with its Worker shell, a shell written in JavaScript, as in Cloudflare's examples/worker-shell.
import { DurableObject } from "cloudflare:workers";
import { WorkspaceServiceProxy, withWorkspace } from "@cloudflare/computer";
import { WorkerShellBackend } from "@cloudflare/computer/backends/worker-shell";
import serve from "./serve.js";

export { WorkspaceServiceProxy };

export class Box extends withWorkspace(class extends DurableObject {}, (self) => ({
  storage: self.ctx.storage,
  backends: [new WorkerShellBackend({ loader: self.env.LOADER, workspace: { binding: "Box", id: self.ctx.id.toString() }, ctx: self.ctx, commands: [] })],
})) {
  async end() { return "ended"; }
}

export default serve;
