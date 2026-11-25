/**
 * cPanel / Passenger entry point for a Next.js standalone build.
 *
 * cPanel's Node.js application manager uses Phusion Passenger, which expects
 * the application to listen on the path given in the PASSENGER_BASE_URI env var
 * (or just serve on the port Passenger provides).
 *
 * This file replaces the default "It works!" placeholder so that the
 * Next.js standalone server runs instead.
 *
 * Setup in cPanel → "Setup Node.js App":
 *   Application root:   the directory that contains this file
 *   Application URL:    your domain (e.g. mytutor.mudaymarketing.com)
 *   Application startup file:  app.js          ← THIS FILE
 *   Node.js version:    20.x (must match the version that built .next)
 *
 * After uploading, run "npm install --production" via cPanel terminal or
 * the "Run NPM Install" button, then restart the app.
 */

const { createServer } = require("http");
const { parse } = require("url");
const path = require("path");

// Passenger sets PORT via the environment; fall back to 3000 for local testing
const port = process.env.PORT || 3000;

// ── Load the Next.js app ────────────────────────────────────────────────────
// With output:"standalone" the build produces a self-contained server entry at
// .next/standalone/server.js.  However that file tries to chdir into its own
// directory and read .next/  relative to itself.  The simplest and most
// reliable approach on cPanel is to use the standard next start path, which
// reads .next/ from the project root.

const next = require("next");
const app = next({
  dev: false,
  dir: __dirname,          // project root where .next/ lives
  port: port,
});
const handle = app.getRequestHandler();

app
  .prepare()
  .then(() => {
    createServer(async (req, res) => {
      try {
        const parsedUrl = parse(req.url, true);
        await handle(req, res, parsedUrl);
      } catch (err) {
        console.error("Error handling", req.url, err);
        res.statusCode = 500;
        res.end("Internal Server Error");
      }
    }).listen(port, () => {
      console.log(`> MyTutor ready on port ${port}`);
    });
  })
  .catch((err) => {
    console.error("Failed to start Next.js server:", err);
    process.exit(1);
  });
