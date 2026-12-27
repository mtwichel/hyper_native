import { coffeeApp } from "./app.tsx";
import { Store } from "./store.ts";

const port = Number(process.env.PORT ?? 4100);
await coffeeApp(new Store()).listen(port, process.env.HOST);
console.log(`Coffee shop at http://localhost:${port}`);
