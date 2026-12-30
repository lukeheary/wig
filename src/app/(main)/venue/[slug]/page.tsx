import { placeProfileMetadata } from "@/server/metadata/place";
import { PlacePage } from "@/components/places/place-page";

export async function generateMetadata({ params }: {
  params: Promise<{ slug: string }>;
}) {
  const { slug } = await params;
  return placeProfileMetadata(slug, "venue");
}

export default function VenuePage() {
  return <PlacePage actionMenuType="venue" />;
}
