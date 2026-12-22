import React, { useSyncExternalStore } from "react";
import { Head, Link } from "@inertiajs/react";
import { increment, isConnected, onStatusChange } from "../counters";

function Counter({ name, title, count, connected, children }) {
  return (
    <section className="flex flex-col rounded-2xl border border-base-content/15 bg-base-100 p-6">
      <h2 className="text-lg font-semibold">{title}</h2>
      <p className="mt-2 grow text-sm leading-6 text-base-content/70">{children}</p>
      <output aria-label={title} className="my-6 text-5xl font-semibold tabular-nums">
        {count}
      </output>
      <button
        type="button"
        aria-label={`Add 1 to ${title}`}
        disabled={!connected}
        onClick={() => increment(name)}
        className="cursor-pointer rounded-lg bg-blue-700 px-4 py-3 font-medium text-white transition-colors hover:bg-blue-800 focus-visible:outline-2 focus-visible:outline-offset-4 disabled:cursor-wait disabled:opacity-50"
      >
        Add 1
      </button>
    </section>
  );
}

export default function LiveProps({ reloads, values }) {
  const connected = useSyncExternalStore(onStatusChange, isConnected, () => false);

  return (
    <main className="mx-auto max-w-3xl px-5 py-10 sm:py-16">
      <Head title="Live props" />
      <div className="flex items-center justify-between text-sm">
        <Link href="/" className="underline underline-offset-4">← Back home</Link>
        <span role="status" className="flex items-center gap-2">
          <span className={`size-2 rounded-full ${connected ? "bg-emerald-500" : "bg-amber-500"}`} />
          {connected ? "Connected" : "Connecting…"}
        </span>
      </div>
      <h1 className="mt-9 text-4xl font-semibold tracking-tight">Live props</h1>
      <p className="mt-3 leading-7">
        <a href="/live-props" target="_blank" rel="noopener" className="font-medium underline underline-offset-4">
          Open a second tab
        </a>{" "}
        and try either button to see both tabs update.
      </p>
      <div className="mt-7 grid gap-4 sm:grid-cols-2">
        <Counter name="reloads" title="Partial reload" count={reloads} connected={connected}>
          Phoenix sends an event. Inertia requests just the <code>reloads</code> prop from the server.
        </Counter>
        <Counter name="values" title="Broadcast value" count={values} connected={connected}>
          Phoenix sends the new <code>values</code> prop with the event. Inertia skips the HTTP request.
        </Counter>
      </div>
      <p className="mt-6 text-sm text-base-content/70">
        Compare the two buttons in your browser’s Network panel. Counts reset when the server restarts.
      </p>
    </main>
  );
}
