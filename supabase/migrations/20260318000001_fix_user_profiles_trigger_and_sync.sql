-- Ensure every auth.users row has a matching public.user_profiles row.
-- Fixes Admin User Management list missing newly created Auth users.

-- 1) Make trigger function idempotent and resilient (upsert).
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
DECLARE
  user_role TEXT;
  user_name TEXT;
  user_phone TEXT;
  user_student_number TEXT;
  user_types_arr TEXT[];
  primary_user_type TEXT;
BEGIN
  user_role := COALESCE(
    NEW.raw_user_meta_data ->> 'role',
    NEW.raw_user_meta_data ->> 'user_role',
    'citizen'
  );

  user_name := COALESCE(
    NEW.raw_user_meta_data ->> 'full_name',
    NEW.raw_user_meta_data ->> 'name',
    split_part(NEW.email, '@', 1)
  );

  user_phone := COALESCE(NEW.raw_user_meta_data ->> 'phone', NULL);
  user_student_number := COALESCE(NEW.raw_user_meta_data ->> 'student_number', NULL);

  -- Avoid violating uniqueness constraints (some deployments enforce uniqueness on these fields)
  IF user_student_number IS NOT NULL AND btrim(user_student_number) <> '' THEN
    IF EXISTS (
      SELECT 1 FROM public.user_profiles p
      WHERE btrim(COALESCE(p.student_number, '')) = btrim(user_student_number)
        AND p.user_id <> NEW.id
    ) THEN
      user_student_number := NULL;
    END IF;
  END IF;

  IF user_phone IS NOT NULL AND btrim(user_phone) <> '' THEN
    IF EXISTS (
      SELECT 1 FROM public.user_profiles p
      WHERE btrim(COALESCE(p.phone, '')) = btrim(user_phone)
        AND p.user_id <> NEW.id
    ) THEN
      user_phone := NULL;
    END IF;
  END IF;

  -- Prefer array user_types, fallback to user_type, default 'student'
  IF (NEW.raw_user_meta_data ? 'user_types') THEN
    BEGIN
      user_types_arr := ARRAY(SELECT jsonb_array_elements_text(NEW.raw_user_meta_data -> 'user_types'));
    EXCEPTION WHEN others THEN
      user_types_arr := NULL;
    END;
  END IF;

  IF user_types_arr IS NULL OR array_length(user_types_arr, 1) IS NULL THEN
    IF (NEW.raw_user_meta_data ? 'user_type') THEN
      user_types_arr := ARRAY[COALESCE(NULLIF(NEW.raw_user_meta_data ->> 'user_type', ''), 'student')];
    ELSE
      user_types_arr := ARRAY['student'];
    END IF;
  END IF;

  primary_user_type := COALESCE(user_types_arr[1], 'student');

  INSERT INTO public.user_profiles (
    user_id,
    role,
    name,
    phone,
    student_number,
    user_type,
    user_types,
    is_active,
    created_at,
    updated_at
  )
  VALUES (
    NEW.id,
    user_role,
    user_name,
    user_phone,
    user_student_number,
    primary_user_type,
    user_types_arr,
    TRUE,
    NEW.created_at,
    NOW()
  )
  ON CONFLICT (user_id) DO UPDATE
  SET
    role = EXCLUDED.role,
    name = COALESCE(EXCLUDED.name, public.user_profiles.name),
    phone = COALESCE(EXCLUDED.phone, public.user_profiles.phone),
    student_number = COALESCE(EXCLUDED.student_number, public.user_profiles.student_number),
    user_type = COALESCE(EXCLUDED.user_type, public.user_profiles.user_type),
    user_types = COALESCE(EXCLUDED.user_types, public.user_profiles.user_types),
    updated_at = NOW();

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 2) Ensure trigger exists on auth.users (hosted Supabase allows this via migrations).
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'on_auth_user_created'
  ) THEN
    CREATE TRIGGER on_auth_user_created
      AFTER INSERT ON auth.users
      FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
  END IF;
END $$;

-- 3) Backfill helper: create/repair profiles for any existing auth.users without profiles.
CREATE OR REPLACE FUNCTION public.sync_missing_user_profiles()
RETURNS void AS $$
BEGIN
  INSERT INTO public.user_profiles (
    user_id, role, name, phone, student_number, user_type, user_types, is_active, created_at, updated_at
  )
  SELECT
    u.id AS user_id,
    COALESCE(u.raw_user_meta_data ->> 'role', u.raw_user_meta_data ->> 'user_role', 'citizen') AS role,
    COALESCE(u.raw_user_meta_data ->> 'full_name', u.raw_user_meta_data ->> 'name', split_part(u.email, '@', 1)) AS name,
    CASE
      WHEN NULLIF(u.raw_user_meta_data ->> 'phone', '') IS NULL THEN NULL
      WHEN EXISTS (
        SELECT 1 FROM public.user_profiles p
        WHERE btrim(COALESCE(p.phone, '')) = btrim(NULLIF(u.raw_user_meta_data ->> 'phone', ''))
          AND p.user_id <> u.id
      ) THEN NULL
      ELSE NULLIF(u.raw_user_meta_data ->> 'phone', '')
    END AS phone,
    CASE
      WHEN NULLIF(u.raw_user_meta_data ->> 'student_number', '') IS NULL THEN NULL
      WHEN EXISTS (
        SELECT 1 FROM public.user_profiles p
        WHERE btrim(COALESCE(p.student_number, '')) = btrim(NULLIF(u.raw_user_meta_data ->> 'student_number', ''))
          AND p.user_id <> u.id
      ) THEN NULL
      ELSE NULLIF(u.raw_user_meta_data ->> 'student_number', '')
    END AS student_number,
    COALESCE(NULLIF(u.raw_user_meta_data ->> 'user_type', ''), 'student') AS user_type,
    CASE
      WHEN (u.raw_user_meta_data ? 'user_types') THEN
        ARRAY(SELECT jsonb_array_elements_text(u.raw_user_meta_data -> 'user_types'))
      ELSE
        ARRAY[COALESCE(NULLIF(u.raw_user_meta_data ->> 'user_type', ''), 'student')]
    END AS user_types,
    TRUE AS is_active,
    u.created_at,
    NOW()
  FROM auth.users u
  WHERE NOT EXISTS (
    SELECT 1 FROM public.user_profiles p WHERE p.user_id = u.id
  )
  ON CONFLICT (user_id) DO NOTHING;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMENT ON FUNCTION public.sync_missing_user_profiles() IS 'Backfills public.user_profiles for any auth.users missing a profile row';

