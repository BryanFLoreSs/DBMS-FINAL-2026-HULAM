import React, { useEffect, useState } from 'react';

function PhotoThumb({ photo, itemName, index }) {
  const [broken, setBroken] = useState(false);
  return (
    <a
      className="photo-link"
      href={photo.signedUrl}
      target="_blank"
      rel="noreferrer"
      aria-label={`Open ${itemName} photo ${index + 1}`}
    >
      {broken ? (
        <span className="photo-fallback">Photo unavailable</span>
      ) : (
        <img
          src={photo.signedUrl}
          alt={`${itemName} photo ${index + 1}`}
          loading="lazy"
          onError={() => setBroken(true)}
        />
      )}
    </a>
  );
}

export function ListingPhotos({ client, listingId, itemName, refreshKey }) {
  const [photos, setPhotos] = useState([]);
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState(false);
  const [retryCount, setRetryCount] = useState(0);

  useEffect(() => {
    let active = true;
    async function load() {
      setLoading(true);
      setFailed(false);
      try {
        const bucket = client.storage.from('equipment-photos');
        const { data: files, error: listError } = await bucket.list(String(listingId));
        if (listError) throw listError;
        const paths = (files || [])
          .filter(file => file.id)
          .map(file => `${listingId}/${file.name}`);
        if (!paths.length) {
          if (active) setPhotos([]);
          return;
        }
        const { data: signed, error: signError } = await bucket.createSignedUrls(paths, 3600);
        if (signError) throw signError;
        if (active) setPhotos((signed || []).filter(item => item?.signedUrl));
      } catch {
        if (active) setFailed(true);
      } finally {
        if (active) setLoading(false);
      }
    }
    load();
    return () => { active = false; };
  }, [client, listingId, refreshKey, retryCount]);

  if (loading) return <p className="muted photo-note">Loading photos…</p>;
  if (failed) {
    return (
      <div className="photo-error">
        <p className="muted photo-note">Could not load photos.</p>
        <button type="button" className="compact quiet" onClick={() => setRetryCount(value => value + 1)}>
          Retry photos
        </button>
      </div>
    );
  }
  if (!photos.length) return <p className="muted photo-note">No photos uploaded yet.</p>;

  return (
    <div className="photo-strip">
      {photos.map((photo, index) => (
        <PhotoThumb
          key={photo.path || photo.signedUrl}
          photo={photo}
          itemName={itemName}
          index={index}
        />
      ))}
    </div>
  );
}
