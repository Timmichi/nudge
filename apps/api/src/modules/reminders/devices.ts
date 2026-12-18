import type { FastifyInstance } from "fastify";
import type { ZodTypeProvider } from "fastify-type-provider-zod";
import type pg from "pg";
import { z } from "zod";
import { Unauthorized } from "../auth/plugin.js";
import type { UserStore } from "../me/users.js";
import { NotFound } from "../promises/routes.js";

// The phones that get your pings (specs/012-reminders, plan.md "Routes"). One row per phone, upserted by token: a phone
// signed in to another account since is that account's now, so a token only ever gets its latest owner's pings.
export interface DeviceStore {
  saveDevice(userId: string, token: string, environment: "sandbox" | "production"): Promise<void>;
}

export function createDeviceStore(pool: pg.Pool): DeviceStore {
  return {
    async saveDevice(userId, token, environment) {
      await pool.query(
        `insert into devices (user_id, token, environment) values ($1, $2, $3)
         on conflict (token) do update set user_id = excluded.user_id, environment = excluded.environment`,
        [userId, token, environment],
      );
    },
  };
}

const Device = z.object({
  // The APNs device token, as hex (what iOS hands the app, written out).
  token: z
    .string()
    .regex(/^[0-9a-fA-F]{64,200}$/)
    .transform((token) => token.toLowerCase()),
  // sandbox: a build run from Xcode; production: TestFlight and the App Store.
  environment: z.enum(["sandbox", "production"]),
});
const BadRequest = z.object({ error: z.literal("bad_request") });

export function deviceRoutes(devices: DeviceStore, users: UserStore) {
  return (app: FastifyInstance): void => {
    app.withTypeProvider<ZodTypeProvider>().post(
      "/v1/devices",
      {
        schema: {
          operationId: "saveDevice",
          summary: "This phone gets your pings",
          description:
            "Sent on each open with the phone's APNs token. Saved by token: a phone signed in to another account " +
            "since gets only this account's pings. 204; 404 before your account is made.",
          security: [{ bearerAuth: [] }],
          body: Device,
          response: { 204: z.null(), 400: BadRequest, 401: Unauthorized, 404: NotFound },
        },
      },
      async (request, reply) => {
        const account = await users.find(request.userId);
        if (account === null) return reply.code(404).send({ error: "not_found" });
        await devices.saveDevice(account.id, request.body.token, request.body.environment);
        return reply.code(204).send(null);
      },
    );
  };
}
