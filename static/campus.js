(() => {
    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (reducedMotion) {
        return;
    }

    window.addEventListener("pageshow", () => {
        document.body.classList.remove("page-transitioning");
    });

    document.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) {
            return;
        }

        const link = event.target.closest("a[data-page-transition]");
        if (
            !link ||
            event.defaultPrevented ||
            event.button !== 0 ||
            event.metaKey ||
            event.ctrlKey ||
            event.shiftKey ||
            event.altKey ||
            link.target === "_blank" ||
            link.hasAttribute("download")
        ) {
            return;
        }

        const destination = new URL(link.href, window.location.href);
        if (destination.origin !== window.location.origin || destination.hash) {
            return;
        }

        event.preventDefault();
        const bounds = link.getBoundingClientRect();
        document.documentElement.style.setProperty(
            "--transition-origin-x",
            `${bounds.left + bounds.width / 2}px`,
        );
        document.documentElement.style.setProperty(
            "--transition-origin-y",
            `${bounds.top + bounds.height / 2}px`,
        );
        document.body.classList.add("page-transitioning");
        window.setTimeout(() => window.location.assign(destination.href), 420);
    });
})();
