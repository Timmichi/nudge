-- F1: your account. One row per Supabase sign-in, made on the first PUT /v1/me.
CREATE TABLE "users" (
    "id" UUID NOT NULL,
    "time_zone" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "users_pkey" PRIMARY KEY ("id")
);
