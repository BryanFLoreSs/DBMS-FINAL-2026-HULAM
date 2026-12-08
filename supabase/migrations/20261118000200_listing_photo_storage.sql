BEGIN;
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES ('equipment-photos','equipment-photos',false,5242880,ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO NOTHING;

CREATE FUNCTION public.owns_equipment_photo(object_name text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog,public,pg_temp
AS $$
    SELECT EXISTS (SELECT FROM public.equipment_listings
        WHERE listing_id::text = split_part(object_name,'/',1)
          AND owner_id = public.active_resident_id())
$$;
REVOKE ALL ON FUNCTION public.owns_equipment_photo(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.owns_equipment_photo(text) TO authenticated;
CREATE POLICY owner_upload_equipment_photo ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id='equipment-photos' AND public.owns_equipment_photo(name));
CREATE POLICY owner_delete_equipment_photo ON storage.objects FOR DELETE TO authenticated
USING (bucket_id='equipment-photos' AND public.owns_equipment_photo(name));
CREATE FUNCTION public.can_read_equipment_photo(object_name text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog,public,pg_temp
AS $$
    SELECT public.owns_equipment_photo(object_name) OR public.is_active_hulam_administrator()
    OR (public.active_resident_id() IS NOT NULL AND EXISTS (
        SELECT FROM public.equipment_listings l WHERE l.listing_id::text=split_part(object_name,'/',1)
        AND l.listing_status='active' AND public.borrow_listing_is_reviewed(l.listing_id)))
$$;
REVOKE ALL ON FUNCTION public.can_read_equipment_photo(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.can_read_equipment_photo(text) TO authenticated;
CREATE POLICY resident_read_equipment_photo ON storage.objects FOR SELECT TO authenticated
USING (bucket_id='equipment-photos' AND public.can_read_equipment_photo(name));
COMMIT;
