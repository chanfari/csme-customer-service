# Customer Service Middle East

A static Arabic RTL customer-service dashboard backed by Supabase.

## Run

Open `index.html` from a static web server or deploy the repository root to a static host. The page uses the Supabase JavaScript client from jsDelivr and connects to the project configured in `index.html`.

## Supabase requirements

The configured project must have working Auth and the tables/columns used by the page:

- `workspaces`: `id`, `name`, `owner_id`
- `apps`: `id`, `workspace_id`, `name`, `platform`, `status`, `created_at`
- `tickets`: `id`, `workspace_id`, `subject`, `customer_name`, `description`, `status`, `priority`, `created_by`, `created_at`
- `workspace_members`: `workspace_id`, `user_id`, `role`

Enable Row Level Security and ensure policies restrict reads and writes to the authenticated user's workspace. The browser intentionally uses a Supabase publishable key; never put a service-role key in this repository. If email confirmation is enabled, users must confirm their email before signing in.

To connect a different Supabase project, update `SUPABASE_URL` and `SUPABASE_KEY` in `index.html` with that project's URL and publishable key.
