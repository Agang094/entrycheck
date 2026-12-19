self.onmessage = ({data}) => {
  try {
    const {demo, bytes, input} = data;
    const buffer = demo ? engine.demo_zip(demo === "ready") : new Uint8Array(bytes);
    self.postMessage({result: review(engine, buffer, input)});
  } catch (e) {
    const safe = e instanceof Error && /^[\u4e00-\u9fff]/.test(e.message);
    self.postMessage({error: safe ? e.message : "检查未完成，请确认压缩包可以正常打开，清单格式正确。"});
  }
};
