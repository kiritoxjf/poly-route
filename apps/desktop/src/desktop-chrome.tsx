import { isTauri } from "@tauri-apps/api/core";
import { getCurrentWindow } from "@tauri-apps/api/window";

export type Theme = "dark" | "light";

const icons = import.meta.glob<string>("./assets/figma/*.svg", {
  eager: true,
  query: "?url",
  import: "default",
});

export function Icon({
  name,
  theme,
  className,
}: {
  name: string;
  theme: Theme;
  className?: string;
}) {
  return (
    <img
      src={icons[`./assets/figma/${theme}-${name}.svg`]}
      alt=""
      className={className}
      draggable={false}
    />
  );
}

export function Titlebar({ theme, onToggle }: { theme: Theme; onToggle: () => void }) {
  const appWindow = isTauri() ? getCurrentWindow() : null;
  const actions = appWindow
    ? [
        { name: "minimize", label: "最小化", run: () => appWindow.minimize() },
        { name: "maximize", label: "最大化／还原", run: () => appWindow.toggleMaximize() },
        { name: "close", label: "关闭窗口", run: () => appWindow.close() },
      ]
    : [];
  const themeLabel = theme === "dark" ? "切换到浅色主题" : "切换到深色主题";

  return (
    <header className="titlebar" data-tauri-drag-region>
      <div className="brand" data-tauri-drag-region>
        <span className="brand-mark" aria-hidden="true" data-tauri-drag-region>
          P
        </span>
        PolyRoute
      </div>
      <div className="window-actions">
        <button
          className="theme-toggle"
          type="button"
          aria-label={themeLabel}
          title={themeLabel}
          onClick={onToggle}
        >
          <Icon name="theme" theme={theme} />
        </button>
        {actions.map(({ name, label, run }) => (
          <button
            key={name}
            className={`window-control ${name}`}
            type="button"
            aria-label={label}
            title={label}
            onClick={() => void run().catch(console.error)}
          >
            <Icon name={name} theme={theme} />
          </button>
        ))}
      </div>
    </header>
  );
}
