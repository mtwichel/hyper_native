import { Buffer } from "node:buffer";

/** A file that a form was sent with. Its name and type are what the user's device says, so check them. */
export interface UploadedFile {
  /** The `name` of the `file-field`. */
  field: string;
  name: string;
  type: string;
  content: Buffer;
}

/** What a request's body holds. Throws if a multipart body is damaged. */
export async function readForm(contentType: string | undefined, bytes: Buffer): Promise<{ form: URLSearchParams; files: UploadedFile[] }> {
  if (!isMultipart(contentType)) return { form: new URLSearchParams(bytes.toString("utf8")), files: [] };
  const form = new URLSearchParams();
  const files: UploadedFile[] = [];
  const data = await new Response(new Uint8Array(bytes), { headers: { "Content-Type": contentType! } }).formData();
  for (const [field, value] of data) {
    if (typeof value === "string") form.append(field, value);
    else files.push({ field, name: value.name, type: value.type, content: Buffer.from(await value.arrayBuffer()) });
  }
  return { form, files };
}

export const isMultipart = (contentType: string | undefined) => /^multipart\/form-data\b/i.test(contentType ?? "");
