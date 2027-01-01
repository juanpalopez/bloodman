import { getWorkspace } from "@cloudflare/computer";

// POST /NAME runs the body as a shell command in the workspace NAME, and answers { stdout, stderr, exitCode }.
// DELETE /NAME ends its container.
export default {
  async fetch(request, env) {
    const box = env.Box.get(env.Box.idFromName(new URL(request.url).pathname.slice(1)));
    try {
      if (request.method === "DELETE") return new Response(await box.end());
      using ws = await getWorkspace(box);
      using run = await ws.runtime.exec(await request.text(), { encoding: "utf8" });
      return Response.json(await run.result());
    } catch (e) {
      return Response.json({ error: String(e?.stack ?? e) }, { status: 500 });
    }
  },
};
