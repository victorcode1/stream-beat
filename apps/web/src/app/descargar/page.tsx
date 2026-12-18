import { DownloadOptions } from "@/components/download-options";
import { PhoneScreenshot } from "@/components/phone-screenshot";
import { Faq } from "@/components/faq";
import { pageMetadata } from "@/lib/metadata";
import { site } from "@/lib/site";
export const metadata = pageMetadata(
  "Descargar para macOS, iPhone, iPad y Android",
  "Descarga los instaladores DMG de StreamBeat Radio y StreamBeat Music para Mac, o instala la edición de radio desde App Store o Google Play.",
  "/descargar",
);
export default function DownloadPage() {
  return (
    <>
      <section className="container download-hero">
        <div>
          <p className="kicker">Descargar StreamBeat</p>
          <h1>
            Tu próxima
            <br />
            favorita está
            <br />a un play.
          </h1>
          <p className="lead">
            La edición de radio ya está disponible para iPhone y iPad en App
            Store y para Android en Google Play.
          </p>
          <DownloadOptions />
          <p className="download-note">
            La tienda muestra la compatibilidad y disponibilidad para tu
            dispositivo.
          </p>
          <ul className="download-facts">
            <li>
              iPhone con iOS 15.0 o posterior; iPad con iPadOS 15.0 o posterior.
            </li>
            <li>Escucha radio sin registrarte.</li>
            <li>Favoritos y listas guardados en el dispositivo.</li>
            <li>Internet necesario para escuchar las emisiones.</li>
          </ul>
          <p>
            La app puede mostrar anuncios. Consulta dentro de la app los aportes
            opcionales para quitarlos y las condiciones de la tienda.
          </p>
        </div>
        <PhoneScreenshot
          name="player"
          alt="Reproductor de StreamBeat Radio con Caracol Radio en vivo"
          priority
        />
      </section>
      <section
        className="container mac-downloads"
        id="macos"
        aria-labelledby="mac-download-title"
      >
        <h2 id="mac-download-title">Descarga directa para Mac</h2>
        <p>
          macOS 12 o posterior. Compatible con Apple Silicon e Intel. Abre el
          DMG y arrastra la app a Aplicaciones.
        </p>
        <div className="mac-download-grid">
          {site.macDownloads.map((edition) => (
            <article key={edition.branch}>
              <h3>{edition.name}</h3>
              <p>{edition.description}</p>
              <p>
                Rama <code>{edition.branch}</code> · Versión {edition.version}
              </p>
              <a className="button button-small" href={edition.url}>
                Descargar {edition.name} (.dmg)
              </a>
            </article>
          ))}
        </div>
      </section>
      <Faq />
    </>
  );
}
