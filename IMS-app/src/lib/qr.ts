/**
 * Equipment QR labels hold "IMS:<tag>", e.g. "IMS:DRN-0001" (written by the desktop app's
 * label sheets). Anything else is refused: the app never opens links or acts on other
 * text found in a QR code, so a planted code cannot send anyone to a fake site.
 */

const TAG = /^[A-Z]{2,4}-[A-Z0-9]{3,12}$/;

/** The asset tag in a scanned or typed label, or null if it is not an IMS label. */
export function tagFromLabel(text: string): string | null {
  const value = text.trim().toUpperCase();
  const tag = value.startsWith('IMS:') ? value.slice(4).trim() : value;
  return TAG.test(tag) ? tag : null;
}
