import { inspector } from "hyper-native/inspector";
import { web } from "hyper-native/web";
import { coffeeApp } from "./app.tsx";
import { Store } from "./store.ts";

const port = Number(process.env.PORT ?? 4100);
const app = coffeeApp(new Store());
// Shows everyone's requests to whoever opens it, so only `npm run coffee` turns it on.
if (process.env.INSPECT) app.use(inspector());
app.use(web({ folder: new URL("../../web/dist", import.meta.url) }));
await app.listen(port, process.env.HOST);
console.log(`Coffee shop at http://localhost:${port}`);
if (process.env.INSPECT) console.log(`Inspector at http://localhost:${port}/_inspect`);
