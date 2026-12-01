const { test } = require("node:test");
const assert = require("node:assert/strict");
const createRouter = require("../routes/tasks");

function getHandler(pool, method, path) {
  const router = createRouter(pool);
  const layer = router.stack.find(
    (item) => item.route &&
      item.route.path === path &&
      item.route.methods[method]
  );
  return layer.route.stack[0].handle;
}

test("GET returns all tasks", async () => {
  const tasks = [{ id: 1, title: "Test task" }];
  const pool = {
    query: async () => ({ rows: tasks })
  };

  const handler = getHandler(pool, "get", "/");

  await handler({}, {
    json: (data) => assert.deepEqual(data, tasks)
  });
});

test("POST creates a task", async () => {
  const task = { id: 1, title: "New task" };
  const pool = {
    query: async (sql, params) => {
      assert.match(sql, /INSERT INTO tasks/);
      assert.deepEqual(params, ["New task"]);
      return { rows: [task] };
    }
  };

  const handler = getHandler(pool, "post", "/");

  await handler({ body: { title: "New task" } }, {
    status: (code) => {
      assert.equal(code, 201);
      return {
        json: (data) => assert.deepEqual(data, task)
      };
    }
  });
});

test("DELETE removes a task", async () => {
  const pool = {
    query: async (sql, params) => {
      assert.match(sql, /DELETE FROM tasks/);
      assert.deepEqual(params, ["1"]);
      return { rows: [] };
    }
  };

  const handler = getHandler(pool, "delete", "/:id");

  await handler({ params: { id: "1" } }, {
    status: (code) => {
      assert.equal(code, 204);
      return { send: () => {} };
    }
  });
});

test("GET handles database errors", async () => {
  const pool = {
    query: async () => {
      throw new Error("Database unavailable");
    }
  };

  const handler = getHandler(pool, "get", "/");
  let statusCode;
  let response;

  await handler({}, {
    status: (code) => {
      statusCode = code;
      return {
        json: (data) => {
          response = data;
        }
      };
    }
  });

  assert.equal(statusCode, 500);
  assert.deepEqual(response, { error: "Database error" });
});
