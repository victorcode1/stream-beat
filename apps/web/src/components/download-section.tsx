import Link from "next/link";
import { DownloadOptions } from "./download-options";
export function DownloadSection() {
  return (
    <section
      className="download-section container"
      aria-labelledby="download-title"
    >
      <div>
        <p className="kicker">Tu próxima emisora te espera</p>
        <h2 id="download-title">Dale play a otro lugar.</h2>
        <p>Instala StreamBeat y empieza a explorar. Sin crear una cuenta.</p>
        <p>
          <Link href="/descargar#windows">Descargar para Windows</Link>
          {" · "}
          <Link href="/descargar#linux">Descargar para Linux</Link>
          {" · "}
          <Link href="/descargar#macos">Descargar para Mac</Link>
        </p>
      </div>
      <DownloadOptions />
    </section>
  );
}
