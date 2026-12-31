const baseUrl = new URL(
  process.env.NEXT_PUBLIC_SITE_URL || "https://streambeat-web.vercel.app",
);
if (!["https:", "http:"].includes(baseUrl.protocol))
  throw new Error("NEXT_PUBLIC_SITE_URL debe ser una URL HTTP o HTTPS.");
export const site = {
  name: "StreamBeat",
  url: baseUrl.origin,
  description:
    "Descubre emisoras de todo el mundo, explora el mapa y escucha tus favoritas en segundo plano. Radio en vivo para iPhone, iPad y Android, sin crear una cuenta.",
  appStore: "https://apps.apple.com/app/streambeat-radio-en-vivo/id6811965825",
  googlePlay:
    "https://play.google.com/store/apps/details?id=com.victorflores.streambeat",
  macDownloads: [
    {
      name: "StreamBeat Radio",
      branch: "radio",
      version: "1.1.27 (40)",
      description: "Emisoras en vivo, mapa mundial y favoritos.",
      url: "https://github.com/victorcode1/stream-beat/releases/download/radio-macos-v1.1.27-40/StreamBeat-Radio-1.1.27-40-macOS.dmg",
    },
    {
      name: "StreamBeat Music",
      branch: "main",
      version: "0.1.5 (19)",
      description:
        "Búsqueda y reproducción de música, además de radio en vivo.",
      url: "https://github.com/victorcode1/stream-beat/releases/download/music-macos-v0.1.5-19/StreamBeat-Music-0.1.5-19-macOS.dmg",
    },
  ],
  windowsDownloads: [
    {
      name: "StreamBeat Radio",
      branch: "radio",
      version: "1.1.28 (41)",
      description: "Emisoras en vivo, mapa mundial y favoritos.",
      url: "https://github.com/victorcode1/stream-beat/releases/download/radio-windows-v1.1.28-41/StreamBeat-Radio-1.1.28-41-Windows.exe",
    },
    {
      name: "StreamBeat Music",
      branch: "main",
      version: "0.1.6 (20)",
      description:
        "Búsqueda y reproducción de música, además de radio en vivo.",
      url: "https://github.com/victorcode1/stream-beat/releases/download/music-windows-v0.1.6-20/StreamBeat-Music-0.1.6-20-Windows.exe",
    },
  ],
  linuxDownloads: [
    {
      name: "StreamBeat Radio",
      branch: "radio",
      version: "1.1.28 (41)",
      description: "Emisoras en vivo, mapa mundial y favoritos.",
      url: "https://github.com/victorcode1/stream-beat/releases/download/radio-linux-v1.1.28-41/StreamBeat-Radio-1.1.28-41-Linux.deb",
    },
    {
      name: "StreamBeat Music",
      branch: "main",
      version: "0.1.6 (20)",
      description:
        "Búsqueda y reproducción de música, además de radio en vivo.",
      url: "https://github.com/victorcode1/stream-beat/releases/download/music-linux-v0.1.6-20/StreamBeat-Music-0.1.6-20-Linux.deb",
    },
  ],
  privacy: "https://victorcode1.github.io/stream-beat/privacy/",
  support: "https://github.com/victorcode1/stream-beat/issues",
  broadcasters: "https://victorcode1.github.io/stream-beat/broadcasters/",
};
export const navigation = [
  { href: "/funcionalidades", label: "Funcionalidades" },
  { href: "/descargar", label: "Descargar" },
  { href: "/contacto", label: "Contacto" },
] as const;
