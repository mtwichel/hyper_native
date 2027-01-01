// Finds components and icons that the server has, and a client of this repository or its example lacks.
import { fileURLToPath } from "node:url";
import { checkApp, checkLibrary, ServerSource } from "../server/src/check.ts";
import { readLibrary } from "../server/src/clients.ts";

const folder = (path) => fileURLToPath(new URL(`../${path}`, import.meta.url));
const problems = [...checkLibrary(new ServerSource(folder("server")), readLibrary()), ...checkApp(folder("examples/coffee"))];
if (problems.length) {
  console.error(problems.join("\n"));
  process.exit(1);
}
