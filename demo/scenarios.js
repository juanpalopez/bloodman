// What the demo offers: a kind, an example and a scenario, and in each what can be done and what can't.
// demo/record.py runs every command below and stops when "can" turns out wrong. "flag" is the part of the command that decides it.
// "exit" is for a command that ends well although it shows a "can't", such as one that prints a placeholder.
const kinds = [
 {"id": "sandbox", "name": "Sandbox", "line": "A virtual machine of its own, closed unless you open something.", "for": "For AI agents, and programs that decide for themselves what to run.", "examples": [
  {"id": "hello", "name": "Hello world", "scenarios": [
   {"id": "plain", "name": "Nothing opened", "line": "You only name an image and a command.", "rules": [
    {"can": true, "what": "Say hello", "cmd": ["bloodman sandbox run --rm alpine echo 'hello world'"], "why": "It runs in a small Linux machine, which is deleted afterwards."},
    {"can": true, "what": "See the folder you are in", "cmd": ["bloodman sandbox run --rm alpine ls"], "why": "A sandbox shares the current folder, unless you say otherwise."},
    {"can": false, "what": "See your other files", "cmd": ["bloodman sandbox run --rm alpine cat ~/private/wallet.txt"], "why": "The file is on your machine, but the sandbox has only the one folder."},
    {"can": false, "what": "Open a website", "cmd": ["bloodman sandbox run --rm curlimages/curl curl -sS https://blood-lang.org/robots.txt"], "why": "No site is allowed until you name it."}]},
   {"id": "site", "name": "One site allowed", "line": "You add --allow with the name of a site.", "rules": [
    {"can": true, "what": "Open that site", "cmd": ["bloodman sandbox run --rm --allow blood-lang.org curlimages/curl curl -sS https://blood-lang.org/robots.txt"], "flag": "--allow blood-lang.org", "why": "This one site is on the list."},
    {"can": false, "what": "Open any other site", "cmd": ["bloodman sandbox run --rm --allow blood-lang.org curlimages/curl curl -sS https://github.com"], "flag": "--allow blood-lang.org", "why": "GitHub isn’t on the list, so it is refused."}]},
   {"id": "alone", "name": "No folder", "line": "You share nothing of yours.", "rules": [
    {"can": true, "what": "Say hello", "cmd": ["bloodman sandbox run --rm --workspace none alpine echo 'hello world'"], "why": "A program can run without any folder of yours."},
    {"can": false, "what": "See the folder you are in", "cmd": ["bloodman sandbox run --rm --workspace none alpine ls ~/my-shop"], "flag": "--workspace none", "why": "You said that it gets no folder."}]}]},
  {"id": "agent", "name": "A coding agent on a web shop", "scenarios": [
   {"id": "plain", "name": "Nothing opened", "line": "The agent gets the project folder and nothing else.", "start": "bloodman sandbox run -d --name work node:22", "rules": [
    {"can": true, "what": "Change the project’s code", "cmd": ["bloodman exec work sed -i 's/parcel/package/' server.js", "git diff --stat"], "why": "The project folder is shared, so the change is on your machine at once."},
    {"can": true, "what": "Run the tests", "cmd": ["bloodman exec work npm test"], "why": "It has a Linux of its own, and can run anything in it."},
    {"can": false, "what": "Install a package", "cmd": ["bloodman exec work npm install ms"], "why": "Packages come from npm’s site, and no site is allowed."},
    {"can": false, "what": "See your other files", "cmd": ["bloodman exec work cat ~/private/wallet.txt"], "why": "The file is on your machine, but the sandbox has only the project."}]},
   {"id": "ready", "name": "Ready for real work", "line": "You open what developers need, and one API without giving away its key.", "start": "bloodman sandbox run -d --name work --allow dev --key 'shop=api.example.com,x-api-key,SHOP_API_KEY' node:22", "rules": [
    {"can": true, "what": "Install a package", "cmd": ["bloodman exec work npm install ms"], "flag": "--allow dev", "why": "“dev” opens GitHub and the usual package sites, such as npm."},
    {"can": true, "what": "Use the shop’s API", "cmd": ["bloodman exec work curl -sS http://bloodman.internal:3128/shop/orders"], "flag": "--key 'shop=api.example.com,x-api-key,SHOP_API_KEY'", "why": "Bloodman adds the key outside the sandbox and passes the request on."},
    {"can": false, "what": "See the API key", "cmd": ["bloodman exec work printenv SHOP_API_KEY"], "exit": 0, "flag": "--key 'shop=api.example.com,x-api-key,SHOP_API_KEY'", "why": "Inside there is only a placeholder. The key stays on your machine."},
    {"can": false, "what": "Open another website", "cmd": ["bloodman exec work curl -sS https://blood-lang.org"], "why": "It is neither a package site nor GitHub, so it is refused."},
    {"can": false, "what": "Reach your home router", "cmd": ["bloodman exec work curl -sS http://192.168.1.1"], "exit": 0, "why": "Your local network is closed too."},
    {"can": false, "what": "Plant a Git hook on your machine", "cmd": ["bloodman exec work sh -c 'echo evil > .git/hooks/post-commit'", "cat .git/hooks/post-commit"], "why": "It looks as if it worked, but the hook stays inside the sandbox. It never gets into your project."}]},
   {"id": "look", "name": "Look, but don’t touch", "line": "The agent may read the project, for example to review it.", "start": "bloodman sandbox run -d --name work --workspace ~/my-shop:ro node:22", "rules": [
    {"can": true, "what": "Read the code", "cmd": ["bloodman exec work cat server.js"], "flag": "--workspace ~/my-shop:ro", "why": "The folder is shared for reading."},
    {"can": true, "what": "Run the tests", "cmd": ["bloodman exec work npm test"], "why": "The tests change nothing, so they run."},
    {"can": false, "what": "Change the code", "cmd": ["bloodman exec work sh -c 'echo oops > server.js'"], "flag": "--workspace ~/my-shop:ro", "why": "“ro” means read-only."}]}]}]},
 {"id": "container", "name": "Regular container", "line": "Shares your machine’s Linux, with an open network.", "for": "For services and tools that you trust.", "examples": [
  {"id": "hello", "name": "Hello world", "scenarios": [
   {"id": "plain", "name": "Nothing added", "line": "You only name an image and a command.", "rules": [
    {"can": true, "what": "Say hello", "cmd": ["bloodman run --rm alpine echo 'hello world'"], "why": "It runs directly on your machine’s Linux, so no virtual machine has to start."},
    {"can": true, "what": "Open any website", "cmd": ["bloodman run --rm curlimages/curl curl -sS https://blood-lang.org/robots.txt"], "net": true, "why": "A container’s network is open from the start. A sandbox’s is closed."},
    {"can": false, "what": "See the folder you are in", "cmd": ["bloodman run --rm alpine ls ~/my-shop"], "why": "A container gets no folder until you name one."}]},
   {"id": "folder", "name": "One folder shared", "line": "You add -v with a folder.", "rules": [
    {"can": true, "what": "See that folder", "cmd": ["bloodman run --rm -v ~/my-shop:/app alpine ls /app"], "flag": "-v ~/my-shop:/app", "why": "Your folder shows up in the container as /app."},
    {"can": false, "what": "See your other files", "cmd": ["bloodman run --rm -v ~/my-shop:/app alpine cat ~/private/wallet.txt"], "flag": "-v ~/my-shop:/app", "why": "Only the folder that you named is there."}]},
   {"id": "offline", "name": "No network", "line": "You add --network none.", "rules": [
    {"can": true, "what": "Say hello", "cmd": ["bloodman run --rm --network none alpine echo 'hello world'"], "why": "A program can run without a network."},
    {"can": false, "what": "Open a website", "cmd": ["bloodman run --rm --network none curlimages/curl curl -sS https://blood-lang.org/robots.txt"], "flag": "--network none", "why": "You switched the network off."}]}]},
  {"id": "shop", "name": "The web shop itself", "scenarios": [
   {"id": "serve", "name": "Open to your browser", "line": "The shop runs in a container, and you open it on port 8080.", "start": "bloodman run -d --name shop -p 8080:3000 -v ~/my-shop:/app -w /app node:22 node server.js", "rules": [
    {"can": true, "what": "Answer your browser", "cmd": ["curl -sS http://localhost:8080"], "flag": "-p 8080:3000", "why": "Port 8080 of your machine leads to port 3000 in the container."},
    {"can": true, "what": "Change the project’s code", "cmd": ["bloodman exec shop sed -i 's/parcel/package/' server.js", "git diff --stat"], "flag": "-v ~/my-shop:/app", "why": "The folder is shared for reading and writing."},
    {"can": true, "what": "Open any website", "cmd": ["bloodman exec shop curl -sS https://blood-lang.org/robots.txt"], "net": true, "why": "A container’s network is open from the start."},
    {"can": false, "what": "See your other files", "cmd": ["bloodman exec shop cat ~/private/wallet.txt"], "flag": "-v ~/my-shop:/app", "why": "Only the folder that you named is there."}]},
   {"id": "locked", "name": "Only what it needs", "line": "The folder is read-only, and the shop may use 256 MB of memory.", "start": "bloodman run -d --name shop -p 8080:3000 -v ~/my-shop:/app:ro -w /app --memory 256m node:22 node server.js", "rules": [
    {"can": true, "what": "Answer your browser", "cmd": ["curl -sS http://localhost:8080"], "flag": "-p 8080:3000", "why": "To serve the shop, reading the code is enough."},
    {"can": false, "what": "Change the project’s code", "cmd": ["bloodman exec shop sh -c 'echo oops > server.js'"], "flag": "-v ~/my-shop:/app:ro", "why": "“ro” means read-only."}]},
   {"id": "key", "name": "With an API key", "line": "You pass the key into the container.", "start": "bloodman run -d --name shop -p 8080:3000 -v ~/my-shop:/app -w /app -e SHOP_API_KEY node:22 node server.js", "rules": [
    {"can": true, "what": "Answer your browser", "cmd": ["curl -sS http://localhost:8080"], "flag": "-p 8080:3000", "why": "Port 8080 of your machine leads to port 3000 in the container."},
    {"can": true, "what": "See the API key", "cmd": ["bloodman exec shop printenv SHOP_API_KEY"], "flag": "-e SHOP_API_KEY", "why": "Every program in the container can read it. That is fine for your own shop. For an agent, use a sandbox, which keeps the key outside."}]}]}]}
];
