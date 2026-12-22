// Both props share one public topic. Connect only while the demo is open.
let channel;
const listeners = new Set();

export function onStatusChange(callback) {
  listeners.add(callback);
  return () => listeners.delete(callback);
}

export function isConnected() {
  return channel?.isJoined() ?? false;
}

function notify() {
  listeners.forEach((callback) => callback(isConnected()));
}

export function increment(counter) {
  channel.push("increment", { counter });
}

export function counterTransport(socket) {
  let subscriptions = 0;

  return {
    onStatusChange,
    subscribe({ name }, event, handler) {
      if (!channel) {
        socket.connect();
        channel = socket.channel(name);
        channel.onError(notify);
        channel.onClose(notify);
        channel.join()
          .receive("ok", notify)
          .receive("error", (reason) => console.error(`Could not join ${name}`, reason))
          .receive("timeout", () => console.error(`Timed out joining ${name}`));
      }

      subscriptions++;
      const ref = channel.on(event, handler);

      return () => {
        channel.off(event, ref);
        if (--subscriptions === 0) {
          channel.leave();
          channel = null;
          socket.disconnect();
          notify();
        }
      };
    },
  };
}
