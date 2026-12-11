import { site } from "@/lib/site";

type DownloadButtonProps = {
  store?: "appStore" | "googlePlay";
};

export function DownloadButton({ store = "googlePlay" }: DownloadButtonProps) {
  const isAppStore = store === "appStore";

  return (
    <a className="button" href={site[store]}>
      <svg
        aria-hidden="true"
        width="21"
        height="23"
        viewBox="0 0 24 24"
        fill="currentColor"
      >
        {isAppStore ? (
          <path d="M17.05 12.54c.03 3.03 2.66 4.04 2.69 4.05-.02.07-.42 1.44-1.39 2.86-.84 1.23-1.71 2.45-3.08 2.48-1.34.03-1.77-.8-3.3-.8-1.52 0-2 .77-3.26.83-1.32.05-2.32-1.33-3.17-2.55-1.73-2.5-3.05-7.08-1.27-10.17a4.92 4.92 0 0 1 4.18-2.53c1.3-.03 2.54.88 3.3.88.76 0 2.19-1.09 3.69-.93.63.03 2.4.26 3.54 1.93-.09.06-2.11 1.23-2.09 3.95ZM14.55 5c.7-.85 1.18-2.03 1.05-3.21-1.01.04-2.24.67-2.97 1.52-.65.75-1.22 1.96-1.07 3.11 1.13.09 2.28-.57 2.99-1.42Z" />
        ) : (
          <path d="M3 2v20l17-10z" />
        )}
      </svg>
      <span>Descargar en {isAppStore ? "App Store" : "Google Play"}</span>
    </a>
  );
}
