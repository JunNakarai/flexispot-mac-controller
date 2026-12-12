"use strict";

const feedback = document.querySelector("output");
let busy = false;
let heldPointer = null;

async function send(path) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 3500);
  try {
    const response = await fetch(path, {
      method: "POST",
      headers: { "X-Desk": "1", "X-Desk-Key": location.hash.slice(1) },
      signal: controller.signal,
    });
    if (response.status === 403) {
      throw new Error("アクセスできません。Macで発行したURLを開き直してください。");
    }
    if (response.status === 409) {
      throw new Error("ほかの操作を処理中です。少し待ってから操作してください。");
    }
    if (!response.ok) {
      throw new Error("送信できませんでした。Macとデスクの接続を確認してください。");
    }
    return response.headers.get("X-Desk-Interrupt") === "1";
  } catch (error) {
    if (error.name === "AbortError" || error instanceof TypeError) {
      throw new Error("通信が途切れました。デスクの状態とWi-Fiを確認してください。");
    }
    throw error;
  } finally {
    clearTimeout(timeout);
  }
}

async function operate(button, pointerId = null) {
  if (busy) return;
  busy = true;
  heldPointer = pointerId;
  const label = button.textContent.trim();
  button.classList.add("sending");
  feedback.classList.remove("error");
  feedback.textContent = `「${label}」を送信中…`;
  try {
    const interrupted = await send("/" + button.value);
    // Only one short pulse may be in flight when the finger is lifted.
    while (heldPointer !== null) {
      await send("/repeat/" + button.value);
    }
    feedback.textContent = interrupted ? "割り込み信号を送信しました" : `「${label}」を送信しました`;
  } catch (error) {
    feedback.classList.add("error");
    feedback.textContent = error.message;
  } finally {
    heldPointer = null;
    busy = false;
    button.classList.remove("sending");
  }
}

function release() {
  heldPointer = null;
}

for (const button of document.querySelectorAll("button")) {
  // Holding Enter must not repeatedly toggle a preset and its interrupt.
  button.onkeydown = event => {
    if (event.repeat && (event.key === "Enter" || event.key === " ")) event.preventDefault();
  };
  button.onclick = event => {
    // Keyboard and assistive clicks have no preceding pointer press.
    if (button.closest(".positions") || event.detail === 0) operate(button);
  };
}

for (const button of document.querySelectorAll(".adjust button")) {
  button.onpointerdown = event => {
    if (busy || !event.isPrimary || event.button !== 0) return;
    button.setPointerCapture(event.pointerId);
    operate(button, event.pointerId);
  };
  button.onpointermove = event => {
    if (event.pointerId !== heldPointer) return;
    const { left, right, top, bottom } = button.getBoundingClientRect();
    if (!(event.buttons & 1) || event.clientX < left || event.clientX > right ||
        event.clientY < top || event.clientY > bottom) release();
  };
  button.onpointerup = button.onpointercancel = button.onlostpointercapture = event => {
    if (event.pointerId === heldPointer) release();
  };
  button.oncontextmenu = event => event.preventDefault();
}

window.addEventListener("blur", release);
window.addEventListener("pagehide", release);
document.addEventListener("visibilitychange", release);
