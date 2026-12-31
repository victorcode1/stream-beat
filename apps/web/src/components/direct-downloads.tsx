type Edition = {
  name: string;
  branch: string;
  version: string;
  description: string;
  url: string;
};

type DirectDownloadsProps = {
  id: string;
  title: string;
  instructions: string;
  fileType: string;
  editions: readonly Edition[];
};

/** Instaladores que se bajan directamente, sin pasar por una tienda. */
export function DirectDownloads({
  id,
  title,
  instructions,
  fileType,
  editions,
}: DirectDownloadsProps) {
  const titleId = `${id}-download-title`;
  return (
    <section
      className="container direct-downloads"
      id={id}
      aria-labelledby={titleId}
    >
      <h2 id={titleId}>{title}</h2>
      <p>{instructions}</p>
      <div className="direct-download-grid">
        {editions.map((edition) => (
          <article key={edition.branch}>
            <h3>{edition.name}</h3>
            <p>{edition.description}</p>
            <p>
              Rama <code>{edition.branch}</code> · Versión {edition.version}
            </p>
            <a className="button button-small" href={edition.url}>
              Descargar {edition.name} ({fileType})
            </a>
          </article>
        ))}
      </div>
    </section>
  );
}
