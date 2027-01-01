// Cloudflare Computer with its container backend, set up as in Cloudflare's examples/container.
import { DurableObject } from "cloudflare:workers";
import { WorkspaceProxy, withWorkspace } from "@cloudflare/computer";
import { ContainerBackend, withWorkspaceContainer } from "@cloudflare/computer/backends/container";
import serve from "./serve.js";

export { WorkspaceProxy };

class Base extends withWorkspaceContainer(class extends DurableObject {}) {
  backend = new ContainerBackend({
    container: () => this,
    workspace: { binding: "Box", id: this.ctx.id.toString() },
    egress: { mode: "direct" },
    instance: "standard-2",
  });
}

export class Box extends withWorkspace(Base, (self) => ({ storage: self.ctx.storage, backends: [self.backend] })) {
  async fetch(request) { return this.backend.handleFetch(request); }
  async end() { await this.ctx.container.destroy(); return "ended"; }
}

export default serve;
