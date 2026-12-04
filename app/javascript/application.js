// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"
import "@fortawesome/fontawesome-free"
import "timeago";
import ClipboardJS from 'clipboard'

document.addEventListener('turbo:load', (event) => {
  const timeago_nodes = document.querySelectorAll('.timeago');
  if (timeago_nodes.length > 0) {
    timeago.render(timeago_nodes);
  }

  const localTimeFormatter = new Intl.DateTimeFormat(undefined, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "numeric",
    minute: "2-digit",
    timeZoneName: "short",
  });
  document.querySelectorAll('time.local-time').forEach((el) => {
    const datetime = el.getAttribute('datetime');
    if (!datetime) return;

    const date = new Date(datetime);
    if (!isNaN(date.getTime())) {
      el.textContent = localTimeFormatter.format(date);
    }
  });

  // Copy to clipboard for key installation on servers
  const clipboard = new ClipboardJS('.clipboard');
  clipboard.on('success', function (e) {
    const textSpan = e.trigger.querySelector('.icon-text > span:not(.icon)');
    if (textSpan) textSpan.textContent = "Copied!";
    e.clearSelection();
  });
})
