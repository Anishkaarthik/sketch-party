BEGIN;

-- ==========================================
-- 1. CREATE PRIVATE HELPER SCHEMA
-- ==========================================

CREATE SCHEMA IF NOT EXISTS private;

-- ==========================================
-- 2. CHECK ROOM MEMBERSHIP
-- ==========================================

CREATE OR REPLACE FUNCTION private.is_room_member(
    p_room_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.room_members
        WHERE room_id = p_room_id
        AND user_id = auth.uid()
    );
$$;

REVOKE ALL ON FUNCTION
private.is_room_member(UUID)
FROM PUBLIC;

GRANT USAGE ON SCHEMA private
TO authenticated;

GRANT EXECUTE ON FUNCTION
private.is_room_member(UUID)
TO authenticated;


-- ==========================================
-- 3. ALLOW AUTHENTICATED PLAYERS TO READ
-- ==========================================

GRANT SELECT ON public.rooms
TO authenticated;

GRANT SELECT ON public.room_members
TO authenticated;


-- ==========================================
-- 4. ROOM READ POLICY
-- ==========================================

DROP POLICY IF EXISTS "Members can view rooms"
ON public.rooms;

CREATE POLICY "Members can view rooms"
ON public.rooms
FOR SELECT
TO authenticated
USING (
    private.is_room_member(id)
);


-- ==========================================
-- 5. PLAYER LIST READ POLICY
-- ==========================================

DROP POLICY IF EXISTS "Members can view players"
ON public.room_members;

CREATE POLICY "Members can view players"
ON public.room_members
FOR SELECT
TO authenticated
USING (
    private.is_room_member(room_id)
);


-- ==========================================
-- 6. READY STATUS UPDATE PERMISSION
-- ==========================================

GRANT UPDATE (is_ready)
ON public.room_members
TO authenticated;

DROP POLICY IF EXISTS "Players update own readiness"
ON public.room_members;

CREATE POLICY "Players update own readiness"
ON public.room_members
FOR UPDATE
TO authenticated
USING (
    user_id = auth.uid()
    AND EXISTS (
        SELECT 1
        FROM public.rooms r
        WHERE r.id = room_members.room_id
        AND r.status = 'waiting'
        AND r.host_id <> auth.uid()
    )
)
WITH CHECK (
    user_id = auth.uid()
);


-- ==========================================
-- 7. ENABLE REALTIME
-- ==========================================

DO $$
BEGIN

    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'rooms'
    ) THEN

        ALTER PUBLICATION supabase_realtime
        ADD TABLE public.rooms;

    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'room_members'
    ) THEN

        ALTER PUBLICATION supabase_realtime
        ADD TABLE public.room_members;

    END IF;

END;
$$;

COMMIT;
