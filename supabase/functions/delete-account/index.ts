import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

function json(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Sign in required." }, 401);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) {
    return json({ error: "Account deletion is not configured on the server." }, 500);
  }

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user }, error: authError } = await userClient.auth.getUser();
  if (authError || !user) return json({ error: "Your session is invalid. Sign in again." }, 401);

  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    // Remove all profile-photo objects belonging to this account before deleting its identity.
    // The bucket is private to account ownership even though profile images are publicly readable.
    const bucket = admin.storage.from("profile-photos");
    const paths: string[] = [];
    const pageSize = 100;
    for (let offset = 0; ; offset += pageSize) {
      const { data: objects, error: listError } = await bucket.list(user.id, {
        limit: pageSize,
        offset,
        sortBy: { column: "name", order: "asc" },
      });
      if (listError) throw new Error("Could not inspect profile photographs: " + listError.message);
      const files = (objects || []).filter((item: { name: string; id?: string | null }) => !!item.id);
      paths.push(...files.map((item: { name: string }) => user.id + "/" + item.name));
      if (!objects || objects.length < pageSize) break;
    }

    if (paths.length) {
      const { error: removeError } = await bucket.remove(paths);
      if (removeError) throw new Error("Could not remove profile photographs: " + removeError.message);
    }

    // Remove donor display names that could identify the deleted account while preserving
    // donation and intervention records for financial accountability.
    const { error: donationError } = await admin
      .from("donations")
      .update({ donor_id: null, donor_name: null })
      .eq("donor_id", user.id);
    if (donationError) throw new Error("Could not anonymise donation records: " + donationError.message);

    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
    if (deleteError) throw new Error("Account deletion failed: " + deleteError.message);

    return json({ success: true, message: "Account and personal profile data permanently deleted." });
  } catch (error) {
    console.error("Account deletion failed:", error);
    return json({
      error: error instanceof Error ? error.message : "Account deletion failed.",
    }, 500);
  }
});
