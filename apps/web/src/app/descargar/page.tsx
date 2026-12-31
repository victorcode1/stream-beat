import { DirectDownloads } from "@/components/direct-downloads";
import { DownloadOptions } from "@/components/download-options";
import { PhoneScreenshot } from "@/components/phone-screenshot";
import { Faq } from "@/components/faq";
import { pageMetadata } from "@/lib/metadata";
import { site } from "@/lib/site";
export const metadata = pageMetadata(
  "Descargar para Windows, Linux, macOS, iPhone, iPad y Android",
  "Descarga los instaladores de StreamBeat Radio y StreamBeat Music para Windows, Linux y Mac, o instala la edición de radio desde App Store o Google Play.",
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
      <DirectDownloads
        id="windows"
        title="Descarga directa para Windows"
        instructions="Windows 10 (1809) o posterior, de 64 bits. Abre el instalador y sigue los pasos; no pide permisos de administrador. Si Windows avisa de que no reconoce la app, elige «Más información» y luego «Ejecutar de todas formas»."
        fileType=".exe"
        editions={site.windowsDownloads}
      />
      <DirectDownloads
        id="macos"
        title="Descarga directa para Mac"
        instructions="macOS 12 o posterior. Compatible con Apple Silicon e Intel. Abre el DMG y arrastra la app a Aplicaciones."
        fileType=".dmg"
        editions={site.macDownloads}
      />
      <DirectDownloads
        id="linux"
        title="Descarga directa para Linux"
        instructions="Ubuntu 22.04, Debian 12, Linux Mint 21 o posteriores, de 64 bits (x86_64). Instala el paquete descargado con «sudo apt install ./StreamBeat-*.deb»."
        fileType=".deb"
        editions={site.linuxDownloads}
      />
      <Faq />
    </>
  );
}
