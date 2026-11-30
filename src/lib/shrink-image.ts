/**
 * Shrinks a photo in the browser before upload (D-051): longest side at most
 * `maxSide` px, re-encoded as JPEG. PNGs stay PNG (they may be scans with text) unless
 * they are bigger than `maxBytes`. Uses canvas.toBlob only (Chrome 109 safe).
 */
export async function shrinkImage(
  file: File,
  maxSide = 1600,
  maxBytes = 2 * 1024 * 1024,
): Promise<File> {
  if (!["image/jpeg", "image/png"].includes(file.type)) return file;
  if (file.type === "image/png" && file.size <= maxBytes) return file;
  const bitmap = await loadImage(file);
  const scale = Math.min(1, maxSide / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.round(bitmap.width * scale);
  canvas.height = Math.round(bitmap.height * scale);
  const context = canvas.getContext("2d");
  if (!context) return file;
  context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise<Blob | null>((resolve) =>
    canvas.toBlob(resolve, "image/jpeg", 0.8),
  );
  if (!blob || blob.size >= file.size) return file;
  const name = file.name.replace(/\.(png|jpe?g)$/i, "") + ".jpg";
  return new File([blob], name, { type: "image/jpeg" });
}

function loadImage(file: File): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const image = new Image();
    image.onload = () => {
      URL.revokeObjectURL(url);
      resolve(image);
    };
    image.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error("not an image"));
    };
    image.src = url;
  });
}
