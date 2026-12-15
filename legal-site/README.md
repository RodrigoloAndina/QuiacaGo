# QuiacaGo legal pages

`build.mjs --draft` creates a private review build with visible placeholders and
`robots.txt` disallowing indexing. A production build requires `site-config.json`
with the confirmed legal operator, address, privacy contact and Supabase
production URL/publishable key. The build copies the current in-app privacy text
from `assets/legal/documents.json` to avoid maintaining a second policy body.

The deletion form signs in with the account email or phone and password, then
calls the authenticated `delete-account` Edge Function. It never accepts a
client-supplied user ID. The Supabase publishable/anon key is public by design;
the service-role key must never be placed in this site.

Do not deploy the draft. Replace the legal placeholders and verify the public
Supabase project and Edge Function before publication.
