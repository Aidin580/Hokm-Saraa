import "dotenv/config";
import { defineConfig } from "drizzle-kit";

// DATABASE_URL comes from .env (see .env.example); never hardcode credentials here.
export default defineConfig({
  dialect: "postgresql",
  schema: "./src/db/schema.ts",
  dbCredentials: { url: process.env.DATABASE_URL ?? "postgresql://postgres:postgres@127.0.0.1:5432/app_db" },
});
