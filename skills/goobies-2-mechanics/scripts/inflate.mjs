// Receive only the selected compressed blocks. No paths or executable game code.
import { readFileSync } from "node:fs";
import { decompress } from "./node_modules/ooz-wasm/index.js";

const bytes = readFileSync(0);
let offset = 0;
while (offset < bytes.length) {
  const packed = bytes.readUInt32LE(offset);
  const size = bytes.readUInt32LE(offset + 4);
  offset += 8;
  if (!packed || !size || size > 65536 || offset + packed > bytes.length) {
    throw new Error("Invalid compressed block");
  }
  process.stdout.write(
    decompress(bytes.subarray(offset, offset + packed), size)
  );
  offset += packed;
}
