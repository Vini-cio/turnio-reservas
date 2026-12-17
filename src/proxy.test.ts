import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { proxy } from "./proxy";

const request = (path: string) => new NextRequest(new URL(path, "http://localhost:3000"));

describe("proxy", () => {
  beforeEach(() => {
    // Sin cookies de sesión el cliente de Supabase no hace peticiones: basta con una URL válida.
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://example.supabase.co");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "test-anon-key");
  });
  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it.each(["/panel", "/mis-citas", "/panel/"])("redirige %s al login con un 307 si no hay sesión", async (path) => {
    const response = await proxy(request(path));
    expect(response.status).toBe(307);
    const location = new URL(response.headers.get("location") ?? "");
    expect(location.pathname).toBe("/login");
    expect(location.searchParams.get("next")).toBe(path);
  });

  it.each(["/", "/login", "/registro", "/p/5eff597f-6383-411e-b000-03c880f57e46", "/panelito"])(
    "deja pasar %s sin sesión",
    async (path) => {
      const response = await proxy(request(path));
      expect(response.status).toBe(200);
      expect(response.headers.get("location")).toBeNull();
    },
  );

  it("responde 404 a /p/<id> que no es un uuid", async () => {
    const response = await proxy(request("/p/no-es-un-uuid"));
    expect(response.headers.get("x-middleware-rewrite")).toContain("/404");
  });

  it("sin variables de entorno no redirige (la página muestra el aviso)", async () => {
    vi.unstubAllEnvs();
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "");
    const response = await proxy(request("/panel"));
    expect(response.status).toBe(200);
  });
});
