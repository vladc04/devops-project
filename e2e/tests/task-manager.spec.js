const { test, expect } = require('@playwright/test');

test('Create, persist and delete a task', async ({ page }) => {
    const taskTitle = `E2E Task ${Date.now()}`;

    // Open the application
    await page.goto('/');

    await expect(
        page.getByRole('heading', { name: /Task Manager/ })
    ).toBeVisible();

    // Verify the new application subtitle
    await expect(
        page.getByText('Organize your tasks. Simplify your workflow.', { exact: true })
    ).toBeVisible();

    // Create a new task
    await page.getByPlaceholder('Enter a new task...').fill(taskTitle);
    await page.getByRole('button', { name: 'Add Task' }).click();

    // Verify that the task is displayed
    const task = page.locator('.task-item').filter({
        hasText: taskTitle
    });

    await expect(task).toBeVisible();

    // Verify persistence after page reload
    await page.reload();
    await expect(task).toBeVisible();

    // Delete the task
    await task.getByRole('button', { name: 'Delete' }).click();

    // Verify that the task was removed
    await expect(task).toHaveCount(0);
});
