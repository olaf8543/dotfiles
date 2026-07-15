---
name: drizzle
description: "EduSchool Drizzle ORM schema and query style. Use for tenant isolation (RLS), composite keys, BaseRepository scoping, db.select, schema enums, and database migrations."
user-invocable: false
---

# EduSchool Drizzle ORM Style Guide

Guidelines for working with Drizzle ORM and schema design in the EduSchool database layer.

## Directories & Configuration

- **Config**: [drizzle.config.ts](file:///home/oh/work/EduSchool/drizzle.config.ts)
- **Schemas**: [src/db/schema/](file:///home/oh/work/EduSchool/src/db/schema/)
- **Main Client/Connection**: [src/db/index.ts](file:///home/oh/work/EduSchool/src/db/index.ts)
- **Migrations**: [drizzle/](file:///home/oh/work/EduSchool/drizzle/)
- **Custom SQL (RLS Triggers)**: [drizzle/custom/0001_security_rls_triggers.sql](file:///home/oh/work/EduSchool/drizzle/custom/0001_security_rls_triggers.sql)

## Database Clients (`db` vs `appDb`)

The system exports two Drizzle database clients from `@/db`:

1. **`db` (Platform Client - Bypasses RLS)**
   - Used for platform-wide operations, seeder operations (`src/db/seed/`), platform admin services, or operations spanning multiple districts.
   - **Warning**: Do NOT import or use this client for tenant-scoped user operations.
2. **`appDb` (RLS Client - Enforces RLS)**
   - Connects to PostgreSQL using the `app_user` role, which enforces Row-Level Security (RLS) policies.
   - Used for all standard tenant-scoped application queries.
   - Must be run within a transaction where `app.current_district` is set.

---

## Tenant Isolation & District Scoping

EduSchool uses a multi-tenant architecture where data is partitioned by `district_id`. This is enforced via Row-Level Security (RLS) at the database layer and scoped repository patterns in the backend.

### 1. Composite Keys for Tenant-Scoped Tables

To prevent data contamination and ensure integrity, every district-scoped table (e.g., `schools`, `buildings`, `classrooms`, `lockers`) must define a composite primary key consisting of `districtId` and `id`:

```typescript
export const schools = pgTable(
  "schools",
  {
    districtId: uuid("district_id")
      .notNull()
      .references(() => districts.id, { onDelete: "cascade" }),
    id: uuid("id").notNull().defaultRandom(),
    name: text("name").notNull(),
    // ...other columns
  },
  (table) => [primaryKey({ columns: [table.districtId, table.id] })],
);
```

### 2. Composite Foreign Keys

Any foreign key reference from a tenant-scoped table to another tenant-scoped table MUST reference both `district_id` and the target ID columns. This is required by the composite primary key constraint:

```typescript
export const buildings = pgTable(
  "buildings",
  {
    districtId: uuid("district_id").notNull(),
    id: uuid("id").notNull().defaultRandom(),
    schoolId: uuid("school_id").notNull(),
    // ...
  },
  (table) => [
    primaryKey({ columns: [table.districtId, table.id] }),
    foreignKey({
      columns: [table.districtId, table.schoolId],
      foreignColumns: [schools.districtId, schools.id],
    }).onDelete("cascade"),
  ],
);
```

### 3. BaseRepository Scoping

All domain-specific repositories must extend [BaseRepository](file:///home/oh/work/EduSchool/src/server/repositories/base.repository.ts):

- **Query Execution (`scoped`)**: Use `this.scoped(async (tx) => { ... })` inside repository methods. This opens a transaction on `appDb` and executes `SELECT set_config('app.current_district', districtId, true)` before running the query callback.
- **Query Filtering (`scope`)**: Use `this.scope(table, ...conditions)` to automatically append the `districtId` equality filter to the query `where` clause (which assists the PostgreSQL query planner in using the district indexes).

```typescript
// Example repository read method
async findById(id: string): Promise<Classroom | undefined> {
  return this.scoped(async (tx) => {
    const [row] = await tx
      .select()
      .from(classrooms)
      .where(this.scope(classrooms, eq(classrooms.id, id)))
      .limit(1);
    return row;
  });
}
```

### 4. Service-Orchestrated Transactions (`withTx`)

For database updates spanning multiple repositories, wrap the sequence in `withTx(districtId, async (tx) => { ... })` at the service layer:

- `withTx` sets `app.current_district` on the transaction client and passes it.
- Repository methods involved must accept the active transaction client `tx: Tx` as an optional parameter.

```typescript
await withTx(districtId, async (tx) => {
  await this.classroomRepository.insert(tx, classroomData);
  await this.lockerRepository.assignLocker(tx, lockerData);
});
```

---

## Naming & Column Conventions

### 1. Naming

- **Tables**: Plural snake_case (`users`, `schools`, `classrooms`).
- **Columns**: snake_case (`district_id`, `created_at`).

### 2. Primary Keys

- Do not use auto-incrementing serial integers. Use UUIDs.
- For platform-level parent tables, use `id: uuid("id").primaryKey().defaultRandom()`.
- For tenant-scoped tables, use `id: uuid("id").notNull().defaultRandom()` combined with `primaryKey({ columns: [table.districtId, table.id] })`.

### 3. Timestamps

Define timestamps explicitly (do not use helper spreads or imports):

```typescript
createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
deletedAt: timestamp("deleted_at", { withTimezone: true }),
```

### 4. Custom Postgres Enums

EduSchool uses PostgreSQL native enums.

- Define enums in [src/db/schema/enums.ts](file:///home/oh/work/EduSchool/src/db/schema/enums.ts) using `pgEnum`.
- Import and use enums in schema tables.

```typescript
import { enrollmentStatusEnum } from "./enums";

export const studentEnrollments = pgTable("student_enrollments", {
  status: enrollmentStatusEnum("status").notNull().default("active"),
});
```

### 5. JSONB Columns

Assign structured TypeScript interfaces to JSONB fields using `.$type<Shape>()` for compile-time safety. Avoid generic or loose types like `Record<string, unknown>`.

```typescript
interface ClassroomSettings {
  allowSelfCheckIn?: boolean;
}

settings: jsonb("settings").$type<ClassroomSettings>().notNull().default({}),
```

---

## Query Style

### 1. Builder API Only

- **Always use `db.select()` / `tx.select()` builder API**.
- **Never use the Drizzle relational `db.query.*` API** (`findMany`, `findFirst`, `with:`). Relational APIs generate complex lateral joins that are hard to optimize, test, and debug.

### 2. Select Single Row

```typescript
// ✅ Good
const [result] = await tx
  .select()
  .from(schools)
  .where(this.scope(schools, eq(schools.id, id)))
  .limit(1);

// ❌ Bad: Relational API
return tx.query.schools.findFirst({ ... });
```

### 3. One-to-Many Queries (Separate Queries)

To retrieve parent records with associated children, perform separate select queries instead of complex aggregations or joins:

```typescript
// ✅ Good: Two simple queries
const [school] = await tx
  .select()
  .from(schools)
  .where(this.scope(schools, eq(schools.id, schoolId)))
  .limit(1);

if (!school) return undefined;

const classroomsList = await tx
  .select()
  .from(classrooms)
  .where(this.scope(classrooms, eq(classrooms.schoolId, schoolId)));

return { ...school, classrooms: classroomsList };
```

### 4. Raw SQL and CTEs

- Within the builder, `sql<T>` is acceptable for functions and casting lacking first-class Drizzle helpers.
- Recursive CTEs should be written in raw SQL via `db.execute(sql`...`)`. Ensure schema variables (e.g. `${schools}`) are interpolated to preserve type safety.

---

## Schema Validation & Common Commands

Before committing schema updates, verify database consistency:

- **Validate Schema**: This makefile script does all of the db seeding and validating itself

  ```bash
  make dev-setup
  ```
