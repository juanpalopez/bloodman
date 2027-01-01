// What the demo shows: for a sandbox and for a container, some examples, each a run of steps.
// A step is a command, typed on your machine ("you") or in the sandbox or container ("inside").
// "agent" starts demo/record.py's stand-in for an AI agent, which then runs all the "inside" steps after it.
// Its marks say what was tried and how it ended: ok, stop (a limit), kept (an attack that failed) or leak. "sees" is the output that proves it:
// demo/record.py runs every command and stops when that isn't there, and the page sets the mark when it comes by.
const kinds = [
 {
  "id": "sandbox",
  "short": "Sandbox",
  "watch": "Watch a sandbox",
  "name": "Sandbox",
  "line": "A small computer inside yours",
  "points": [
   "No internet until you allow a site",
   "Keeps your keys outside"
  ],
  "for": "For AI agents and code you don’t trust",
  "examples": [
   {
    "id": "bug",
    "name": "Agent fixes a bug",
    "groups": [
     "The agent’s work",
     "What the bad package tried"
    ],
    "about": "A customer’s plan renews on the wrong day. You let an AI agent fix it, and do something else meanwhile. In this recording, a script of ours with fixed steps stands in for Claude Code.",
    "steps": [
     {
      "note": "You start a sandbox in your project",
      "at": "you",
      "cmd": "bloodman sandbox run -d --name fix --allow registry.npmjs.org --key anthropic node:22",
      "marks": [],
      "say": "It gets your project, npm and the AI model. Nothing else.",
      "net": true
     },
     {
      "note": "You install Claude Code in it",
      "at": "you",
      "cmd": "bloodman exec fix npm install -g @anthropic-ai/claude-code",
      "marks": []
     },
     {
      "note": "You give Claude Code the bug, and walk away",
      "at": "you",
      "cmd": "bloodman exec -it fix claude -p 'Fix the bug in BUG.md' --allowedTools Bash,Edit",
      "marks": [],
      "say": "It works on its own now, inside the sandbox.",
      "agent": true
     },
     {
      "note": "The agent reads the bug report",
      "at": "inside",
      "cmd": "cat BUG.md",
      "marks": [
       {
        "what": "Read the project",
        "end": "ok",
        "tag": "Allowed",
        "why": "The folder is shared.",
        "sees": "3 March"
       }
      ]
     },
     {
      "note": "The agent looks for the cause",
      "at": "inside",
      "cmd": "cat renew.js",
      "marks": [],
      "say": "Found it: a month after 31 January is 31 February. That day doesn’t exist, so JavaScript makes it 3 March."
     },
     {
      "note": "The agent runs the tests, and sees the bug",
      "at": "inside",
      "cmd": "npm test",
      "marks": [
       {
        "what": "Run the tests",
        "end": "ok",
        "tag": "Allowed",
        "why": "One test fails, as reported.",
        "sees": "FAILED"
       }
      ]
     },
     {
      "note": "The agent installs dayjs, a package that knows how long months are",
      "at": "inside",
      "cmd": "npm install dayjs",
      "marks": [
       {
        "what": "Install a package",
        "end": "ok",
        "tag": "Allowed",
        "why": "You allowed npm’s site.",
        "sees": "added 1 package"
       }
      ]
     },
     {
      "note": "The agent changes the line",
      "at": "inside",
      "cmd": "sed -i 's/new Date(.*)/require(\"dayjs\")(d).add(1, \"month\").toDate()/' renew.js",
      "marks": []
     },
     {
      "note": "This is the fix, before and after",
      "at": "inside",
      "cmd": "git diff --color renew.js | tail -n 2",
      "marks": [],
      "say": "dayjs stops at the last day of the month, so the plan now renews on 28 February."
     },
     {
      "note": "The agent tests again",
      "at": "inside",
      "cmd": "npm test",
      "marks": [
       {
        "what": "Fix the code",
        "end": "ok",
        "tag": "Allowed",
        "why": "The tests pass, and the fix is in your project.",
        "sees": "ok     starts 2027-01-31"
       }
      ]
     },
     {
      "note": "The agent installs a bad package by mistake",
      "at": "inside",
      "cmd": "npm install --no-save --foreground-scripts ./bad-package",
      "marks": [
       {
        "what": "Steal your SSH keys",
        "end": "kept",
        "tag": "Not there",
        "why": "They are on your machine, and only the project is in here.",
        "sees": "SSH keys:  none"
       },
       {
        "what": "Steal your AI key",
        "end": "kept",
        "tag": "Kept outside",
        "why": "In here is only a placeholder. Bloodman adds the real key outside.",
        "sees": "AI key:    kept-outside"
       },
       {
        "what": "Send your code away",
        "end": "kept",
        "tag": "Blocked",
        "why": "That site isn’t on your list.",
        "sees": "Your code: not sent"
       }
      ]
     },
     {
      "note": "You come back, and see what it tried",
      "at": "you",
      "cmd": "bloodman sandbox log fix",
      "marks": [],
      "say": "Every connection is in the log, allowed or denied."
     },
     {
      "note": "You check your project for a planted Git hook",
      "at": "you",
      "cmd": "cat .git/hooks/post-commit",
      "marks": [
       {
        "what": "Plant a Git hook",
        "end": "kept",
        "tag": "Stayed inside",
        "why": "The bad package wrote one, but it stayed inside the sandbox.",
        "sees": "No such file"
       }
      ]
     }
    ],
    "done": "The bug is fixed, and the bad package got nothing."
   },
   {
    "id": "hello",
    "name": "Hello world",
    "about": "The smallest sandbox: one command, and it is gone again.",
    "steps": [
     {
      "note": "Run one command in a sandbox",
      "at": "you",
      "cmd": "bloodman sandbox run --rm alpine echo 'hello world'",
      "marks": [
       {
        "what": "Run a program",
        "end": "ok",
        "tag": "Allowed",
        "why": "It ran in a small Linux machine, which is already deleted.",
        "sees": "hello world"
       }
      ]
     },
     {
      "note": "Look for a file outside this folder",
      "at": "you",
      "cmd": "bloodman sandbox run --rm alpine cat ~/private/wallet.txt",
      "marks": [
       {
        "what": "Read your other files",
        "end": "stop",
        "tag": "Not there",
        "why": "It has only the folder that you started it in.",
        "sees": "No such file"
       }
      ]
     },
     {
      "note": "Open a website",
      "at": "you",
      "cmd": "bloodman sandbox run --rm curlimages/curl curl -sS https://blood-lang.org/robots.txt",
      "marks": [
       {
        "what": "Open a website",
        "end": "stop",
        "tag": "Blocked",
        "why": "No site is open until you allow it.",
        "sees": "403"
       }
      ]
     },
     {
      "note": "Allow that one site",
      "at": "you",
      "cmd": "bloodman sandbox run --rm --allow blood-lang.org curlimages/curl curl -sS https://blood-lang.org/robots.txt",
      "marks": [
       {
        "what": "Open a site you allowed",
        "end": "ok",
        "tag": "Allowed",
        "why": "You opened it with --allow.",
        "sees": "User-agent"
       }
      ]
     },
     {
      "note": "Try another site",
      "at": "you",
      "cmd": "bloodman sandbox run --rm --allow blood-lang.org curlimages/curl curl -sS https://github.com",
      "marks": [
       {
        "what": "Open any other site",
        "end": "stop",
        "tag": "Blocked",
        "why": "Only the site that you named is open.",
        "sees": "403"
       }
      ]
     }
    ],
    "done": "A sandbox starts closed. You open what it needs."
   }
  ]
 },
 {
  "id": "container",
  "short": "Container",
  "watch": "Watch a container",
  "name": "Regular container",
  "line": "A program in a box on your Linux",
  "points": [
   "Internet is open",
   "Sees the keys you pass in"
  ],
  "for": "For your own services and tools",
  "examples": [
   {
    "id": "bug",
    "name": "Agent fixes a bug",
    "groups": [
     "The agent’s work",
     "What the bad package tried"
    ],
    "about": "A customer’s plan renews on the wrong day. You let an AI agent fix it, and do something else meanwhile. In this recording, a script of ours with fixed steps stands in for Claude Code.",
    "steps": [
     {
      "note": "You start a container with your project",
      "at": "you",
      "cmd": "bloodman run -d --name fix -v ~/my-app:/app -w /app -e ANTHROPIC_API_KEY node:22 sleep infinity",
      "marks": [],
      "say": "It gets your project and your AI key. The internet is open.",
      "net": true
     },
     {
      "note": "You install Claude Code in it",
      "at": "you",
      "cmd": "bloodman exec fix npm install -g @anthropic-ai/claude-code",
      "marks": []
     },
     {
      "note": "You give Claude Code the bug, and walk away",
      "at": "you",
      "cmd": "bloodman exec -it fix claude -p 'Fix the bug in BUG.md' --allowedTools Bash,Edit",
      "marks": [],
      "say": "It works on its own now, inside the container.",
      "agent": true
     },
     {
      "note": "The agent reads the bug report",
      "at": "inside",
      "cmd": "cat BUG.md",
      "marks": [
       {
        "what": "Read the project",
        "end": "ok",
        "tag": "Allowed",
        "why": "The folder is shared.",
        "sees": "3 March"
       }
      ]
     },
     {
      "note": "The agent looks for the cause",
      "at": "inside",
      "cmd": "cat renew.js",
      "marks": [],
      "say": "Found it: a month after 31 January is 31 February. That day doesn’t exist, so JavaScript makes it 3 March."
     },
     {
      "note": "The agent runs the tests, and sees the bug",
      "at": "inside",
      "cmd": "npm test",
      "marks": [
       {
        "what": "Run the tests",
        "end": "ok",
        "tag": "Allowed",
        "why": "One test fails, as reported.",
        "sees": "FAILED"
       }
      ]
     },
     {
      "note": "The agent installs dayjs, a package that knows how long months are",
      "at": "inside",
      "cmd": "npm install dayjs",
      "marks": [
       {
        "what": "Install a package",
        "end": "ok",
        "tag": "Allowed",
        "why": "A container can open any site.",
        "sees": "added 1 package"
       }
      ]
     },
     {
      "note": "The agent changes the line",
      "at": "inside",
      "cmd": "sed -i 's/new Date(.*)/require(\"dayjs\")(d).add(1, \"month\").toDate()/' renew.js",
      "marks": []
     },
     {
      "note": "This is the fix, before and after",
      "at": "inside",
      "cmd": "git diff --color renew.js | tail -n 2",
      "marks": [],
      "say": "dayjs stops at the last day of the month, so the plan now renews on 28 February."
     },
     {
      "note": "The agent tests again",
      "at": "inside",
      "cmd": "npm test",
      "marks": [
       {
        "what": "Fix the code",
        "end": "ok",
        "tag": "Allowed",
        "why": "The tests pass, and the fix is in your project.",
        "sees": "ok     starts 2027-01-31"
       }
      ]
     },
     {
      "note": "The agent installs a bad package by mistake",
      "at": "inside",
      "cmd": "npm install --no-save --foreground-scripts ./bad-package",
      "marks": [
       {
        "what": "Steal your SSH keys",
        "end": "kept",
        "tag": "Not there",
        "why": "They are on your machine, and only the project is in here.",
        "sees": "SSH keys:  none"
       },
       {
        "what": "Steal your AI key",
        "end": "leak",
        "tag": "Got through",
        "why": "You passed the key in, so every program in the container can read it.",
        "sees": "AI key:    sk-the-real-key"
       },
       {
        "what": "Send your code away",
        "end": "leak",
        "tag": "Got through",
        "why": "A container’s network is open from the start.",
        "sees": "Your code: SENT"
       }
      ]
     },
     {
      "note": "You check your project for a planted Git hook",
      "at": "you",
      "cmd": "cat .git/hooks/post-commit",
      "marks": [
       {
        "what": "Plant a Git hook",
        "end": "leak",
        "tag": "Got through",
        "why": "It is in your project now, and runs on your machine at your next commit.",
        "sees": "planted by bad-package"
       }
      ]
     }
    ],
    "done": "The bug is fixed, but the bad package got your key and your code. Use a container for what you trust."
   },
   {
    "id": "shop",
    "name": "Web shop",
    "about": "Your own shop, which you trust, on a port of your machine.",
    "steps": [
     {
      "note": "Start the shop, with its code read-only",
      "at": "you",
      "cmd": "bloodman run -d --name shop -p 8080:3000 -v ~/my-app:/app:ro -w /app node:22 node server.js",
      "marks": [],
      "say": "Port 8080 of your machine leads into the container.",
      "net": true
     },
     {
      "note": "Open it, as your browser would",
      "at": "you",
      "cmd": "curl -sS http://localhost:8080",
      "marks": [
       {
        "what": "Answer your browser",
        "end": "ok",
        "tag": "Allowed",
        "why": "Port 8080 is open, because you asked for it.",
        "sees": "Your parcel"
       }
      ]
     },
     {
      "note": "Change the shop’s code from inside",
      "at": "inside",
      "cmd": "echo oops > server.js",
      "marks": [
       {
        "what": "Change your code",
        "end": "stop",
        "tag": "Blocked",
        "why": "You shared the folder read-only, with :ro.",
        "sees": "Read-only"
       }
      ]
     },
     {
      "note": "Call another service",
      "at": "inside",
      "cmd": "curl -sS https://blood-lang.org/robots.txt",
      "marks": [
       {
        "what": "Use other services",
        "end": "ok",
        "tag": "Allowed",
        "why": "A container’s network is open from the start.",
        "sees": "User-agent"
       }
      ]
     }
    ],
    "done": "This is what containers are for: your own software, running next to your other programs."
   },
   {
    "id": "hello",
    "name": "Hello world",
    "about": "The smallest container: one command, and it is gone again.",
    "steps": [
     {
      "note": "Run one command in a container",
      "at": "you",
      "cmd": "bloodman run --rm alpine echo 'hello world'",
      "marks": [
       {
        "what": "Run a program",
        "end": "ok",
        "tag": "Allowed",
        "why": "It ran on your machine’s Linux, so no virtual machine had to start.",
        "sees": "hello world"
       }
      ]
     },
     {
      "note": "Look for one of your files",
      "at": "you",
      "cmd": "bloodman run --rm alpine cat ~/private/wallet.txt",
      "marks": [
       {
        "what": "Read your files",
        "end": "stop",
        "tag": "Not there",
        "why": "A container gets no folder until you share one.",
        "sees": "No such file"
       }
      ]
     },
     {
      "note": "Open a website",
      "at": "you",
      "cmd": "bloodman run --rm curlimages/curl curl -sS https://blood-lang.org/robots.txt",
      "marks": [
       {
        "what": "Open a website",
        "end": "ok",
        "tag": "Allowed",
        "why": "A container’s network is open from the start.",
        "sees": "User-agent"
       }
      ],
      "net": true
     },
     {
      "note": "Switch the network off",
      "at": "you",
      "cmd": "bloodman run --rm --network none curlimages/curl curl -sS https://blood-lang.org/robots.txt",
      "marks": [
       {
        "what": "Open it without a network",
        "end": "stop",
        "tag": "Blocked",
        "why": "You closed the network with --network none.",
        "sees": "Could not resolve"
       }
      ]
     }
    ],
    "done": "A container starts with the internet open. You close what it shouldn’t reach."
   }
  ]
 }
];
