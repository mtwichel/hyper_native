import { inspector } from "hyper-native/inspector";
import { createApp } from "./app.tsx";
import { Store } from "./store.ts";

const port = Number(process.env.PORT ?? __PORT__);
const app = createApp(new Store());
// Shows everyone's requests to whoever opens it, so only `npm run dev` turns it on.
if (process.env.INSPECT) app.use(inspector());
await app.listen(port, process.env.HOST);
console.log(`__NAME__ at http://localhost:${port}`);
if (process.env.INSPECT) console.log(`Inspector at http://localhost:${port}/_inspect`);
