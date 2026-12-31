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

The public ticket form also requires a complaint owner's phone number. The selected country code is combined with the local number and stored in E.164 format, for example `+212600000000`. Support staff can see the saved phone number on the ticket.

## Gemini reply suggestions

The ticket screen has an optional **Suggest reply with Gemini** action. Suggestions are drafts for staff review and are never sent automatically. The ticket title, description, and priority are sent to Google Gemini to draft the reply; do not include information you are not permitted to share with that provider. The Edge Function authenticates the user, verifies `owner`/`admin`/`staff` access to the ticket, and enforces an atomic limit of 20 suggestions per user per hour. The Gemini API key and Supabase service-role key stay server-side; they are never included in the static page.

1. Run the updated SQL script to create the private AI usage counter table.
2. In Supabase, open **Edge Functions → Secrets** and add `GEMINI_API_KEY` using a key from Google AI Studio. Supabase provides its own `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` to functions; do not add those keys to GitHub or the browser.
3. Deploy `supabase/functions/suggest-ticket-reply` with the Supabase CLI from the repository root:

   ```sh
   supabase functions deploy suggest-ticket-reply --project-ref rbzydybiygyoeyxnxuqw
   ```

   This is a terminal command, not SQL. The static website deployment does not deploy Supabase Edge Functions.

## Troubleshooting

- **Email registration without confirmation:** In Supabase, open **Authentication → Sign In / Providers → Email**, enable email sign-ups, and disable **Confirm email**. The workspace owner approves new requests and chooses the member role. This dashboard option must be changed manually; it cannot be set by SQL.
- **Phone registration / missing SMS:** Enable **Phone** under **Authentication → Sign In / Providers**, configure the SMS provider and sender, verify the provider balance/credentials and destination-country permissions, and inspect the provider delivery logs. Enter the number in international format such as `+212...`; the page includes a resend cooldown and displays provider errors. Supabase's SMS delivery depends on your configured provider and account.
- **Approving accounts:** New accounts request to join the support workspace. The owner opens the Team tab, selects `customer`, `staff`, or `admin`, then approves or rejects. Approved accounts see workspace apps and tickets according to their role.
- **Password recovery:** Add the GitHub Pages URL to **Authentication → URL Configuration → Redirect URLs**. Email users can request a reset link; phone users sign in with a new SMS code.
- **Adding apps:** Only owners and admins can add apps. The SQL script grants authenticated table access and RLS still enforces the workspace role.
- **Receiving support tickets:** Owners, admins, and staff see tickets in the Tickets tab. If loading fails, the page displays the database error. Public ticket submissions are routed to the original support workspace named `Sofiane - Customer Service Middle East`.
- **WhatsApp communities/groups:** Management of existing WhatsApp communities/groups is not available through the supported WhatsApp Business API. This project does not use unofficial automation that could expose account credentials or risk blocking the number.

## Role permissions

| Action | Owner | Admin | Staff | Customer |
|---|---|---|---|---|
| View apps | Yes | Yes | Yes | Yes |
| Add/delete apps | Yes | Yes | No | No |
| View tickets | Yes | Yes | Yes | No |
| Create/close tickets | Yes | Yes | Yes | No |
| Delete tickets | Yes | Yes | No | No |
| Use Gemini reply draft | Yes | Yes | Yes | No |
| View team | Yes | Yes | Yes | No |
| Add/change/remove team members | Yes | Add staff/customer; cannot edit owner/admin | No | No |
| Approve/reject join requests | Yes | No | No | No |

The page hides and disables unavailable controls. Supabase RLS and role-checked database functions also reject unauthorized direct API calls.
