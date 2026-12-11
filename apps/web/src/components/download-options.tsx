import { DownloadButton } from "./download-button";

export function DownloadOptions() {
  return (
    <div className="download-options" aria-label="Descargas oficiales">
      <DownloadButton store="appStore" />
      <DownloadButton store="googlePlay" />
    </div>
  );
}
