CREATE TABLE IF NOT EXISTS public.driver_profiles (
  user_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  full_name text NOT NULL CHECK (char_length(full_name) BETWEEN 1 AND 80),
  phone text NOT NULL CHECK (char_length(phone) BETWEEN 8 AND 24),
  auto_registration text NOT NULL CHECK (char_length(auto_registration) BETWEEN 3 AND 24),
  service_area text NOT NULL CHECK (char_length(service_area) BETWEEN 2 AND 100),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS driver_profiles_registration_unique
  ON public.driver_profiles (upper(auto_registration));

CREATE TABLE IF NOT EXISTS public.live_driver_locations (
  user_id uuid PRIMARY KEY REFERENCES public.driver_profiles (user_id) ON DELETE CASCADE,
  display_name text NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 80),
  service_area text NOT NULL CHECK (char_length(service_area) BETWEEN 2 AND 100),
  latitude numeric(6, 3) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude numeric(6, 3) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS live_driver_locations_updated_at_idx
  ON public.live_driver_locations (updated_at DESC);

CREATE OR REPLACE FUNCTION public.set_live_driver_location_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at = pg_catalog.now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.set_live_driver_location_updated_at() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_live_driver_location_updated_at() TO authenticated;

DROP TRIGGER IF EXISTS set_live_driver_location_updated_at ON public.live_driver_locations;
CREATE TRIGGER set_live_driver_location_updated_at
  BEFORE INSERT OR UPDATE ON public.live_driver_locations
  FOR EACH ROW EXECUTE FUNCTION public.set_live_driver_location_updated_at();

ALTER TABLE public.driver_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_driver_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_driver_locations REPLICA IDENTITY FULL;

DROP POLICY IF EXISTS "Drivers can read their own profile" ON public.driver_profiles;
CREATE POLICY "Drivers can read their own profile"
  ON public.driver_profiles FOR SELECT TO authenticated
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Drivers can update their own profile" ON public.driver_profiles;
CREATE POLICY "Drivers can update their own profile"
  ON public.driver_profiles FOR UPDATE TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Anyone can read fresh approximate locations" ON public.live_driver_locations;
CREATE POLICY "Anyone can read fresh approximate locations"
  ON public.live_driver_locations FOR SELECT TO anon, authenticated
  USING (
    updated_at > now() - interval '90 seconds'
    AND updated_at < now() + interval '30 seconds'
  );

DROP POLICY IF EXISTS "Drivers can publish their own location" ON public.live_driver_locations;
CREATE POLICY "Drivers can publish their own location"
  ON public.live_driver_locations FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Drivers can update their own location" ON public.live_driver_locations;
CREATE POLICY "Drivers can update their own location"
  ON public.live_driver_locations FOR UPDATE TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Drivers can remove their own location" ON public.live_driver_locations;
CREATE POLICY "Drivers can remove their own location"
  ON public.live_driver_locations FOR DELETE TO authenticated
  USING (auth.uid() = user_id);

GRANT SELECT, UPDATE ON public.driver_profiles TO authenticated;
GRANT SELECT ON public.live_driver_locations TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.live_driver_locations TO authenticated;

CREATE OR REPLACE FUNCTION public.create_zipride_driver_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.raw_user_meta_data ->> 'zipride_driver' = 'true' THEN
    INSERT INTO public.driver_profiles (
      user_id,
      full_name,
      phone,
      auto_registration,
      service_area
    )
    VALUES (
      NEW.id,
      btrim(NEW.raw_user_meta_data ->> 'full_name'),
      btrim(NEW.raw_user_meta_data ->> 'phone'),
      upper(btrim(NEW.raw_user_meta_data ->> 'auto_registration')),
      btrim(NEW.raw_user_meta_data ->> 'service_area')
    );
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.create_zipride_driver_profile() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_zipride_driver_profile() TO supabase_auth_admin;

DROP TRIGGER IF EXISTS zipride_driver_profile_on_signup ON auth.users;
CREATE TRIGGER zipride_driver_profile_on_signup
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.create_zipride_driver_profile();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'live_driver_locations'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.live_driver_locations;
  END IF;
END
$$;

CREATE EXTENSION IF NOT EXISTS pg_cron;
SELECT cron.unschedule(jobid)
FROM cron.job
WHERE jobname = 'zipride-expire-stale-locations';
SELECT cron.schedule(
  'zipride-expire-stale-locations',
  '* * * * *',
  $$DELETE FROM public.live_driver_locations WHERE updated_at < now() - interval '2 minutes'$$
);
