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

Enable Row Level Security and run the SQL setup below. The browser intentionally uses a Supabase publishable key; never put a service-role key in this repository.

To connect a different Supabase project, update `SUPABASE_URL` and `SUPABASE_KEY` in `index.html` with that project's URL and publishable key.

## Roles and public support tickets

Run `supabase/roles-and-tickets.sql` in the Supabase SQL Editor. It is safe to rerun after updates and creates:

- Owner, admin, staff, and customer workspace roles
- Pending workspace access requests with owner approval and role assignment
- Row Level Security policies for workspaces, team members, apps, and tickets
- A public ticket-submission function that does not expose write access to the whole tickets table

Public users can submit tickets. Authenticated users with `owner`, `admin`, or `staff` roles can view and manage tickets; the owner approves pending workspace requests and chooses the account role. An owner/admin can also add a user directly by entering the user's Supabase Auth UUID in the Team tab.

The public ticket form accepts the user's ID in the voice-chat app and up to five image/video attachments. Each file must be 10 MB or smaller. Re-run the updated SQL script after pulling changes to add the ticket fields, create the private `support-ticket-attachments` bucket, and apply its upload/read policies. Attachments are private and signed links are available to workspace support staff.

## Troubleshooting

- **Email registration without confirmation:** In Supabase, open **Authentication → Sign In / Providers → Email**, enable email sign-ups, and disable **Confirm email**. The workspace owner approves new requests and chooses the member role. This dashboard option must be changed manually; it cannot be set by SQL.
- **Phone registration:** Enable **Phone** under **Authentication → Sign In / Providers**, configure an SMS provider and sender under **Authentication → Providers / SMS**, then test with an allowed phone. Users receive a one-time SMS code and request workspace access after verification.
- **Approving accounts:** New accounts request to join the support workspace. The owner opens the Team tab, selects `customer`, `staff`, or `admin`, then approves or rejects. Approved accounts see workspace apps and tickets according to their role.
- **Password recovery:** Add the GitHub Pages URL to **Authentication → URL Configuration → Redirect URLs**. Email users can request a reset link; phone users sign in with a new SMS code.
- **Adding apps:** Only owners and admins can add apps. The SQL script grants authenticated table access and RLS still enforces the workspace role.
- **Receiving support tickets:** Owners, admins, and staff see tickets in the Tickets tab. If loading fails, the page displays the database error. Public ticket submissions are routed to the original support workspace named `Sofiane - Customer Service Middle East`.
