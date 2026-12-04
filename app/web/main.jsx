import { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';

function App() {
  const [notes, setNotes] = useState([]);
  const [text, setText] = useState('');
  const [error, setError] = useState('');

  const load = () =>
    fetch('/api/notes')
      .then((r) => (r.ok ? r.json() : Promise.reject(r.status)))
      .then(setNotes)
      .catch(() => setError('Could not load notes.'));

  useEffect(() => {
    load();
  }, []);

  async function add(e) {
    e.preventDefault();
    const r = await fetch('/api/notes', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text }),
    });
    if (!r.ok) return setError('Could not save the note.');
    setText('');
    setError('');
    load();
  }

  return (
    <main>
      <h1>Notes</h1>
      <form onSubmit={add}>
        <input aria-label="Note" value={text} onChange={(e) => setText(e.target.value)} maxLength={500} required />
        <button>Add</button>
      </form>
      {error && <p role="alert">{error}</p>}
      <ul>
        {notes.map((n) => (
          <li key={n._id}>{n.text}</li>
        ))}
      </ul>
    </main>
  );
}

createRoot(document.getElementById('root')).render(<App />);
