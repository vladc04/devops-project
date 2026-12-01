import { render, screen, fireEvent, waitFor } from '@testing-library/react';
import '@testing-library/jest-dom';
import App from './App';

beforeEach(() => {
  global.fetch = jest.fn().mockResolvedValue({
    ok: true,
    json: async () => []
  });
});

afterEach(() => {
  jest.restoreAllMocks();
  delete global.fetch;
});

test('renders Task Manager interface', async () => {
  render(<App />);
  expect(screen.getByText(/Task Manager/i)).toBeInTheDocument();
  expect(screen.getByPlaceholderText('Enter a new task...')).toBeInTheDocument();
  await screen.findByText(/No tasks yet/i);
});

test('displays tasks returned by the API', async () => {
  global.fetch.mockResolvedValue({
    ok: true,
    json: async () => [{ id: 1, title: 'Test task' }]
  });

  render(<App />);
  expect(await screen.findByText('Test task')).toBeInTheDocument();
});

test('adds a new task', async () => {
  render(<App />);

  fireEvent.change(screen.getByPlaceholderText('Enter a new task...'), {
    target: { value: 'New task' }
  });

  fireEvent.click(screen.getByRole('button', { name: 'Add Task' }));

  await waitFor(() => {
    expect(global.fetch).toHaveBeenCalledWith('/api/tasks', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ title: 'New task' })
    });
  });

  await waitFor(() => {
    expect(screen.getByPlaceholderText('Enter a new task...')).toHaveValue('');
  });
});

test('deletes an existing task', async () => {
  global.fetch.mockResolvedValueOnce({
    ok: true,
    json: async () => [{ id: 1, title: 'Test task' }]
  });

  render(<App />);
  await screen.findByText('Test task');

  fireEvent.click(screen.getByRole('button', { name: 'Delete' }));

  await waitFor(() => {
    expect(global.fetch).toHaveBeenCalledWith('/api/tasks/1', {
      method: 'DELETE'
    });
  });

  await waitFor(() => {
    expect(screen.queryByText('Test task')).not.toBeInTheDocument();
  });
});
