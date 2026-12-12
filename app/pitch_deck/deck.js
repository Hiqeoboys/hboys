(() => {
  const SLIDE_W = 1920;
  const SLIDE_H = 1080;

  const slides = Array.from(document.querySelectorAll(".slide"));
  const prevBtn = document.getElementById("btn-prev");
  const nextBtn = document.getElementById("btn-next");
  const indicator = document.getElementById("slide-indicator");
  const overviewBtn = document.getElementById("btn-overview");
  const closeOverviewBtn = document.getElementById("btn-close-overview");
  const overviewModal = document.getElementById("overview-modal");
  const overviewGrid = document.getElementById("overview-grid");
  const fullscreenBtn = document.getElementById("btn-fullscreen");
  const printBtn = document.getElementById("btn-print");
  const stageViewport = document.getElementById("stage-viewport");

  let current = 0;

  function pad(n) {
    return String(n).padStart(2, "0");
  }

  function updateScale() {
    if (window.innerWidth <= 960) {
      document.documentElement.style.setProperty("--slide-scale", "1");
      return;
    }
    const availW = Math.max(320, stageViewport.clientWidth - 16);
    const availH = Math.max(240, window.innerHeight - 116);
    const scale = Math.min(availW / SLIDE_W, availH / SLIDE_H, 1);
    document.documentElement.style.setProperty("--slide-scale", scale.toFixed(4));
  }

  function renderOverview() {
    overviewGrid.innerHTML = "";
    slides.forEach((slide, idx) => {
      const eyebrow = slide.querySelector(".eyebrow")?.textContent?.trim() || `Slide ${idx + 1}`;
      const title =
        slide.querySelector(".cover-title, .action-title")?.textContent?.trim() ||
        `Slide ${idx + 1}`;
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "overview-item" + (idx === current ? " is-current" : "");
      btn.setAttribute("aria-label", `Buka Slide ${idx + 1}: ${title}`);
      const label = document.createElement("span");
      label.textContent = `${pad(idx + 1)} / ${pad(slides.length)} · ${eyebrow}`;
      const heading = document.createElement("strong");
      heading.textContent = title;
      btn.append(label, heading);
      btn.addEventListener("click", () => {
        goTo(idx);
        closeOverview();
      });
      overviewGrid.appendChild(btn);
    });
  }

  function goTo(index, updateHash = true) {
    const clamped = Math.max(0, Math.min(slides.length - 1, index));
    current = clamped;
    slides.forEach((slide, idx) => {
      const active = idx === current;
      slide.classList.toggle("is-active", active);
      slide.setAttribute("aria-hidden", active ? "false" : "true");
    });
    indicator.textContent = `Slide ${pad(current + 1)} / ${pad(slides.length)}`;
    prevBtn.disabled = current === 0;
    nextBtn.disabled = current === slides.length - 1;
    if (updateHash) {
      history.replaceState(null, "", `#slide-${current + 1}`);
    }
    if (!overviewModal.hidden) {
      renderOverview();
    }
  }

  function openOverview() {
    renderOverview();
    overviewModal.hidden = false;
    overviewBtn.setAttribute("aria-expanded", "true");
    closeOverviewBtn.focus();
  }

  function closeOverview() {
    overviewModal.hidden = true;
    overviewBtn.setAttribute("aria-expanded", "false");
    overviewBtn.focus();
  }

  function parseHash() {
    const match = window.location.hash.match(/^#slide-(\d+)$/);
    if (!match) return 0;
    const idx = Number(match[1]) - 1;
    return Number.isFinite(idx) ? idx : 0;
  }

  prevBtn.addEventListener("click", () => goTo(current - 1));
  nextBtn.addEventListener("click", () => goTo(current + 1));
  overviewBtn.addEventListener("click", () => {
    if (overviewModal.hidden) openOverview();
    else closeOverview();
  });
  closeOverviewBtn.addEventListener("click", closeOverview);
  overviewModal.addEventListener("click", (event) => {
    if (event.target === overviewModal) closeOverview();
  });
  printBtn.addEventListener("click", () => window.print());

  fullscreenBtn.addEventListener("click", async () => {
    try {
      if (!document.fullscreenElement) {
        await document.documentElement.requestFullscreen();
        fullscreenBtn.textContent = "Keluar Layar Penuh";
      } else {
        await document.exitFullscreen();
        fullscreenBtn.textContent = "Layar Penuh";
      }
    } catch {
      fullscreenBtn.textContent = "Layar Penuh (F11)";
    }
  });

  document.addEventListener("fullscreenchange", () => {
    fullscreenBtn.textContent = document.fullscreenElement ? "Keluar Layar Penuh" : "Layar Penuh";
    updateScale();
  });

  document.addEventListener("keydown", (event) => {
    if (!overviewModal.hidden) {
      if (event.key === "Escape") {
        event.preventDefault();
        closeOverview();
        return;
      }
      if (event.key === "Tab") {
        const focusables = Array.from(
          overviewModal.querySelectorAll("button:not([disabled]), [href], [tabindex]:not([tabindex='-1'])")
        );
        if (focusables.length > 0) {
          const first = focusables[0];
          const last = focusables[focusables.length - 1];
          if (event.shiftKey && document.activeElement === first) {
            event.preventDefault();
            last.focus();
          } else if (!event.shiftKey && document.activeElement === last) {
            event.preventDefault();
            first.focus();
          }
        }
      }
      return;
    }
    if (event.key === "ArrowRight" || event.key === "PageDown" || event.key === " ") {
      if (document.activeElement?.tagName === "BUTTON" && event.key === " ") return;
      event.preventDefault();
      goTo(current + 1);
    } else if (event.key === "ArrowLeft" || event.key === "PageUp") {
      event.preventDefault();
      goTo(current - 1);
    } else if (event.key === "Home") {
      event.preventDefault();
      goTo(0);
    } else if (event.key === "End") {
      event.preventDefault();
      goTo(slides.length - 1);
    } else if (event.key.toLowerCase() === "g") {
      event.preventDefault();
      openOverview();
    }
  });

  window.addEventListener("resize", updateScale);
  window.addEventListener("hashchange", () => goTo(parseHash(), false));

  goTo(parseHash(), false);
  updateScale();
})();
