/** Finds components and icons that an app's server names, and one of its clients lacks. */
import { existsSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, relative, resolve } from "node:path";
import type * as TypeScript from "typescript";
import { builtInIcons, clientNames, coreIcons, readClient, type ClientName, type ClientSource } from "./clients.ts";

type Ts = typeof TypeScript;
/** Something the server names, and where. */
export interface Named {
  name: string;
  at: string;
  /** The clients that lack it on purpose. */
  without: ClientName[];
}

export class ServerSource {
  private ts: Ts;
  private program: TypeScript.Program;
  private checker: TypeScript.TypeChecker;
  private files: TypeScript.SourceFile[];

  /** `folder` has the server, and a `tsconfig.json` itself or in `server/`. */
  constructor(private folder: string) {
    // The app's own, so that this package needs none.
    this.ts = createRequire(join(folder, "package.json"))("typescript");
    const { ts } = this;
    const config = ["tsconfig.json", "server/tsconfig.json"].map((file) => join(folder, file)).find(existsSync);
    if (!config) throw new Error(`No tsconfig.json in ${folder} or its server/`);
    const { options, fileNames } = ts.parseJsonConfigFileContent(ts.readConfigFile(config, ts.sys.readFile).config, ts.sys, dirname(config));
    this.program = ts.createProgram(fileNames, options);
    this.checker = this.program.getTypeChecker();
    this.files = this.program.getSourceFiles().filter(({ fileName }) => {
      const path = relative(folder, fileName);
      return !path.startsWith("..") && !/(^|\/)(node_modules|tests?)\/|\.test\.tsx?$/.test(path);
    });
  }

  private at(node: TypeScript.Node) {
    const file = node.getSourceFile();
    return `${relative(this.folder, file.fileName)}:${file.getLineAndCharacterOfPosition(node.getStart()).line + 1}`;
  }

  private visit(see: (node: TypeScript.Node) => void) {
    const each = (node: TypeScript.Node) => {
      see(node);
      this.ts.forEachChild(node, each);
    };
    this.files.forEach(each);
  }

  /** The tags that this folder adds to JSX. `@missing` in the comment of one names the clients that lack it, or all. */
  components(): Named[] {
    const { ts } = this;
    const found = new Map<string, Named>();
    this.visit((node) => {
      if (!ts.isInterfaceDeclaration(node) || node.name.text !== "IntrinsicElements") return;
      for (const { name, declarations = [] } of this.checker.getTypeAtLocation(node).getProperties()) {
        const declaration = declarations.find((each) => this.files.includes(each.getSourceFile()));
        if (!declaration) continue;
        const tag = ts.getJSDocTags(declaration).find((each) => each.tagName.text === "missing");
        const text = ts.getTextOfJSDocComment(tag?.comment) ?? "";
        const named = clientNames.filter((client) => text.split(":")[0].match(/\w+/g)?.includes(client));
        found.set(name, { name, at: this.at(declaration), without: !tag ? [] : named.length ? named : clientNames });
      }
    });
    return [...found.values()];
  }

  /** The icons in the markup, as far as TypeScript can tell which text an expression has. */
  icons(): Named[] {
    const { ts, checker } = this;
    const found = new Map<string, Named>();
    const seen = new Set<TypeScript.Node>();
    /** Where a property is declared whose value becomes an icon, such as `icon` in `<item icon={place.icon}>`. */
    const properties = new Set<TypeScript.Node>();

    const read = (value: TypeScript.Expression | undefined) => {
      if (!value || seen.has(value)) return;
      seen.add(value);
      if (ts.isStringLiteralLike(value)) found.set(value.text, found.get(value.text) ?? { name: value.text, at: this.at(value), without: [] });
      else if (ts.isJsxExpression(value) || ts.isParenthesizedExpression(value) || ts.isAsExpression(value) || ts.isSatisfiesExpression(value) || ts.isNonNullExpression(value)) read(value.expression);
      else if (ts.isConditionalExpression(value)) [value.whenTrue, value.whenFalse].forEach(read);
      else if (ts.isBinaryExpression(value)) {
        if (value.operatorToken.kind !== ts.SyntaxKind.AmpersandAmpersandToken) read(value.left);
        read(value.right);
      } else {
        const type = checker.getTypeAtLocation(value);
        const texts = (type.isUnion() ? type.types : [type]).filter((each) => each.isStringLiteral());
        for (const { value: name } of texts) if (!found.has(name)) found.set(name, { name, at: this.at(value), without: [] });
        if (!texts.length) follow(checker.getSymbolAtLocation(ts.isPropertyAccessExpression(value) ? value.name : value));
      }
    };
    const follow = (symbol: TypeScript.Symbol | undefined) => {
      for (const declaration of symbol?.declarations ?? []) {
        if (properties.has(declaration)) continue;
        if (ts.isVariableDeclaration(declaration)) read(declaration.initializer);
        else if (ts.isBindingElement(declaration)) {
          read(declaration.initializer);
          const name = declaration.propertyName ?? declaration.name;
          if (ts.isIdentifier(name)) follow(checker.getPropertyOfType(checker.getTypeAtLocation(declaration.parent), name.text));
        } else {
          properties.add(declaration);
          if (ts.isPropertyAssignment(declaration)) read(declaration.initializer);
        }
      }
    };
    const isIcon = (object: TypeScript.Expression, name: string) => {
      const type = checker.getContextualType(object);
      const property = type && checker.getPropertyOfType(checker.getNonNullableType(type), name);
      return property?.declarations?.some((each) => properties.has(each));
    };

    let known;
    do {
      known = properties.size;
      this.visit((node) => {
        if (ts.isJsxAttribute(node)) {
          const name = node.name.getText();
          const tag = node.parent.parent.tagName.getText();
          const isBuiltIn = /^[a-z]/.test(tag);
          if (isBuiltIn ? /(^|-)icon$/.test(name) || (tag === "icon" && name === "name") : isIcon(node.parent, name)) read(node.initializer);
        } else if (ts.isPropertyAssignment(node) && isIcon(node.parent, node.name.getText().replace(/["']/g, ""))) read(node.initializer);
      });
    } while (properties.size > known);
    return [...found.values()];
  }
}

const problem = (kind: string, { name, at, without }: Named, clients: ClientSource[], has: (client: ClientSource) => boolean) => {
  const lacking = clients.filter((client) => !without.includes(client.name) && !has(client)).map((client) => client.name);
  return lacking.length ? [`The ${kind} "${name}" (${at}) is not registered in ${lacking.join(", ")}.`] : [];
};

/** Compares an app's server with those of `ios/`, `android/`, `flutter/` and `web/` that it has. */
export function checkApp(folder: string): string[] {
  folder = resolve(folder);
  const clients = clientNames.flatMap((name) => readClient(name, join(folder, name)) ?? []);
  const server = new ServerSource(folder);
  const icons = coreIcons();
  // A name that is not in the call itself can still be in the file.
  const has = (kind: "component" | "icon", name: string) => {
    return (client: ClientSource) => client.registered(kind).has(name) || (client.hasUnreadable(kind) && client.mentions(name));
  };
  return [
    ...server.components().flatMap((each) => problem("component", each, clients, has("component", each.name))),
    ...server.icons().filter(({ name }) => !icons.has(name)).flatMap((each) => problem("icon", each, clients, has("icon", each.name))),
  ];
}

/** Compares the server's types with what each client of the library has. */
export function checkLibrary(server: ServerSource, clients: ClientSource[]): string[] {
  const components = clients.map((client) => new Set([...client.registered("component"), ...client.keys(/inputs/)]));
  const icons = new Map(clients.map((client) => [client, builtInIcons(client)]));
  const names = new Set([...icons.values()].flatMap((each) => [...each]));
  return [
    ...server.components().flatMap((each) => {
      // Some, such as `tab` and `option`, are part of another element. No client registers those, but each has to know them.
      const isRegistered = components.some((tags) => tags.has(each.name));
      return problem("component", each, clients, (client) =>
        isRegistered ? components[clients.indexOf(client)].has(each.name) : client.mentions(each.name));
    }),
    ...[...names].flatMap((name) => {
      const at = clients.filter((client) => icons.get(client)!.has(name)).map((client) => client.name).join(", ");
      return problem("icon", { name, at: `in ${at}`, without: [] }, clients, (client) => icons.get(client)!.has(name));
    }),
  ];
}
