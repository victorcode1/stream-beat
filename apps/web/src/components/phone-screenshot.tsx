import Image from "next/image";
type Props = {
  name: "map" | "explore" | "player";
  alt: string;
  priority?: boolean;
};
export function PhoneScreenshot({ name, alt, priority = false }: Props) {
  return (
    <div className="phone">
      <Image
        src={`/screenshots/${name}-1.1.26.webp`}
        alt={alt}
        width={1320}
        height={2868}
        sizes="(max-width: 600px) 65vw, 300px"
        priority={priority}
      />
    </div>
  );
}
