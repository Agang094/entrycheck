"use strict";
const $ = id => document.getElementById(id);
const presets = {
  design: "作品图 | 1 | *.jpg;*.png\n设计说明 | 1 | *.pdf;*.docx;*.txt",
  text: "正文 | 1 | *.docx;*.doc;*.pdf",
  photo: "组照 | 3 | *.jpg;*.jpeg\n图片说明 | 1 | *.txt;*.docx;*.pdf",
  source: "标识图 | 1 | *.png;*.jpg\n矢量源稿 | 1 | *.svg;*.ai;*.eps;*.cdr\n设计说明 | 1 | *.pdf;*.docx;*.txt",
  mascot: "主视觉 | 1 | *主视觉*.jpg;*主视觉*.png\n三视图 | 1 | *三视图*.jpg;*三视图*.png\n应用图 | 2 | *应用*.jpg;*应用*.png"
};
const explanations = {
  UnsupportedPath: "路径含有不支持的字符、层级或长度。请改用简短的相对路径。",
  Duplicate: "同一路径出现多次。解压时可能覆盖，请为不同稿件分开命名。",
  CaseCollision: "路径仅英文字母大小写不同，在部分电脑上会发生冲突。",
  FileAsFolder: "这个位置同时被当成文件和文件夹，请更改名称。",
  Empty: "目录标示为零字节，请确认是否漏存了内容。",
  Encrypted: "目录显示文件已加密。请核对主办方是否接受加密材料。",
  Metadata: "已忽略系统生成的辅助文件。",
  Unused: "未分配给必交项。请确认收件方是否需要这份附加材料。"
};
const node = (parent, tag, text, style) => {
  const el = document.createElement(tag);
  if (style) el.className = style;
  if (text != null) el.textContent = text;
  parent.append(el);
  return el;
};
function button(parent, label, onclick) {
  const b = node(parent, "button", label);
  b.type = "button";
  b.addEventListener("click", onclick);
  return b;
}
function visibleChar(c) {
  if (c == null) return "文本结束";
  const names = {" ":"半角空格","　":"全角空格","\t":"制表符","\n":"换行","\u00a0":"不换行空格","\u200b":"零宽空格","+":"半角加号 +","＋":"全角加号 ＋"};
  return names[c] || "“" + pathText(c) + "”";
}
const pathText = s => String(s).replace(/[\x00-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/gu, c=>"[U+"+c.codePointAt(0).toString(16).toUpperCase().padStart(4,"0")+"]");
function group(title) {
  const root = node($("report"), "section", null, "group");
  node(root,"h4",title);
  return root;
}
function pair(parent, label, value, kind = "path") {
  const line = node(parent,"div",null,"pair");
  node(line,"strong",label);
  node(line,"span",value,kind);
}
let picked, request, engineURL, workerURL;
function launch() {
  if (!workerURL) {
    engineURL = URL.createObjectURL(new Blob([engineSource], {type:"text/javascript"}));
    workerURL = URL.createObjectURL(new Blob(["import * as engine from ", JSON.stringify(engineURL), ";\n", workerSource], {type:"text/javascript"}));
  }
  return new Worker(workerURL, {type:"module"});
}
function state(label, tone, idle = false) {
  $("badge").className = "badge " + tone;
  $("badge").textContent = label;
  $("empty").hidden = !idle;
  $("report").replaceChildren();
  $("report").hidden = idle;
  $("results").setAttribute("aria-busy",String(label === "检查中"));
  $("status").textContent = label;
  $("run").disabled = label === "检查中";
}
function clearResult() {
  queue.cancel();
  request = undefined;
  state(picked ? "等待检查" : "等待材料", "", true);
  $("emptyTitle").textContent = picked ? "已选择压缩包" : "先看一份会漏掉的材料";
  $("emptyText").textContent = picked ? "核对清单后点击“开始检查”。如果压缩包里只有一个总文件夹，可以勾选“略过一层”。" :
    "封面也是图片。公告要求另附一张作品图时，只有封面就还差一份。试试两份示例的区别。";
}
function reveal() {
  if (matchMedia("(max-width:825px)").matches) $("results").scrollIntoView({block:"start"});
}
function failure(message) {
  state("未完成","bad");
  const err = node($("report"),"div",null,"band bad");
  node(err,"h3","暂时无法检查");
  node(err,"p",message);
  $("status").textContent = message;
  button(node($("report"),"div",null,"bottom"),"返回设置",clearResult);
  reveal();
}
function saveReport(details) {
  const text = Array.from($("report").children)
    .filter(el => !el.matches("details, .bottom"))
    .map(el => el.innerText).join("\n\n").trimEnd();
  const lines = details.report.paths.map((p,i)=>"#"+(i+1)+"  "+pathText(p));
  const items = details.report.findings.map(f=>"#"+(f.index+1)+"  "+explanations[f.reason]+(f.related==null?"":"  相关条目 #"+(f.related+1)));
  const contents = ["EntryCheck · 本地目录报告", text, "完整目录索引", lines.join("\n"), "全部文件提示",items.join("\n") || "无",
    "仅核对目录和输入的文字。文件内容、真实格式和参赛资格仍需另行确认。"].join("\n\n");
  const u = URL.createObjectURL(new Blob(["\ufeff",contents],{type:"text/plain;charset=utf-8"}));
  const a = node(document.body,"a");
  a.href = u;
  a.download = "EntryCheck-材料检查报告.txt";
  a.click();
  a.remove();
  setTimeout(()=>URL.revokeObjectURL(u),1000);
}
function success(details) {
  const {report:r,roles,issues,messages,differences,counts} = details;
  const {demo,input} = request;
  const a = r.allocation, s = a.shortage;
  const tone = issues ? "bad" : messages ? "warn" : "ok";
  const label = issues ? "需修改" : messages ? "有提醒" : "已核对";
  state((demo?"示例 · ":"")+label,tone);
  const banner = node($("report"),"div",null,"band "+tone);
  const headline = s ? "至少还缺 "+(s.slots.length-s.files.length)+" 份可用材料" :
    issues ? "份数已够，仍有项目需修改" : messages ? "必交项已配齐，请核对额外文件" : "所列检查项均符合";
  node(banner,"h3",headline);
  node(banner,"p","已匹配 "+a.matched+" / "+a.file_by_slot.length+" 份　·　"+issues+" 项问题　·　"+messages+" 条提醒");
  node($("report"),"p",(demo?"示例数据，未使用你的文件或清单\n":"")+pathText(input.filename)+(r.root?"　略过外层 "+pathText(r.root)+"/":""),"filemeta");
  if(s) {
    const box = group("为什么缺件");
    const tally = new Map();
    for(const slot of s.slots){
      const name = roles[r.role_by_slot[slot]].label;
      tally.set(name,(tally.get(name)||0)+1);
    }
    node(box,"p",[...tally].map(([name,n])=>name+" × "+n).join("、")+"，共需 "+s.slots.length+" 份。符合其中任一条件的文件共 "+s.files.length+" 份。");
    const ul = node(box,"ul");
    for(const idx of s.files) node(ul,"li",pathText(r.paths[idx]),"path");
    node(box,"p","同一份文件只能用一次。请补充满足上述要求的独立文件，或检查路径和目录层级。","small");
  }
  const assign = group("材料分配");
  const numbers = new Map();
  r.role_by_slot.forEach((role, i)=>{
    const rule = roles[role], n = (numbers.get(role)||0)+1, index = a.file_by_slot[i];
    numbers.set(role,n);
    pair(assign,rule.label+(rule.count>1?" "+n:""),index<0?"本次未分配":pathText(r.paths[index]),index<0?"needs":"path");
  });
  if (demo) node(assign, "p", "示例要求另交一张 JPG 或 PNG 作品图、一张名为封面.jpg 的图，以及一份 PDF 说明。","small");
  if (input.expected || counts) {
    const box = group("文字核对");
    if(input.expected) {
      for(const label of input.checkName ? ["邮件主题","压缩包名"] : ["邮件主题"]){
        const d = differences.find(x=>x.field===label);
        if(d) pair(box,label,"第 "+d.position+" 个字符不同。应为"+visibleChar(d.expected)+"，实际为"+visibleChar(d.actual)+"。","needs");
        else pair(box,label,"与要求一致");
      }
    }
    if (counts) {
      const cap = input.limit === "" ? "" : " / "+input.limit;
      pair(box,"说明字数",counts.scalars+cap+(counts.within_limit===false?"，已超出 "+(counts.scalars-Number(input.limit))+" 字":""),counts.within_limit===false?"needs":"path");
      node(box,"p","按 Unicode 标量计，含标点和换行。UTF-8 占 "+counts.utf8_bytes+" 字节，UTF-16 占 "+counts.utf16_units+" 个单元。","small");
    }
  }
  if (r.findings.length) {
    const problems = group("文件提示");
    const sorted = [...r.findings].sort((a,b)=>Number(b.blocking)-Number(a.blocking));
    for (const f of sorted.slice(0,12)){
      const line = node(problems,"div",null,"issue "+(f.blocking?"bad":"neutral"));
      node(line,"b","#"+(f.index+1)+"  "+pathText(r.paths[f.index]),"flow");
      node(line,"p",explanations[f.reason]+(f.related==null?"":" 相关条目 #"+(f.related+1)+"。"));
    }
    if (sorted.length>12) node(problems,"p","还有 "+(sorted.length-12)+" 条，请保存报告查看全部。","minor");
  }
  const info = node($("report"),"details");
  node(info,"summary","完整目录索引（"+r.paths.length+" 条）");
  info.addEventListener("toggle",()=>{
    if (info.open && !info.querySelector("ol")) {
      const ol = node(info,"ol");
      for(const p of r.paths) node(ol,"li",pathText(p),"flow");
    }
  });
  const actions = node($("report"),"div",null,"bottom");
  if(demo) {
    button(actions,"返回我的清单",clearResult);
    button(actions, demo==="ready"?"查看缺件示例":"补一张图再检查",()=>run(demo==="ready"?"missing":"ready"));
  }else{
    button(actions,"重新选择文件",()=>$("file").click());
    button(actions,"保存文本报告",()=>saveReport(details));
  }
  $("status").textContent=headline;
  reveal();
}
const queue = scheduler({launch, success, failure});
function run(demo) {
  clearResult();
  if(!demo && !picked) {failure("请先选择一份 ZIP 压缩包。想了解用法可以先试示例。");return;}
  const input = demo ? {
    rules:"封面 | 1 | 封面.jpg\n作品图 | 1 | *.jpg;*.png\n设计说明 | 1 | *.pdf",
    filename:"模拟投稿.zip", strip:true,caseSensitive:false, expected:"",actual:"",checkName:false,copy:"",limit:""
  } : {
    rules:$("rules").value, filename:picked.name, strip:$("strip").checked,
    caseSensitive:$("sensitive").checked, expected:$("expected").value,
    actual:$("actual").value, checkName:$("checkName").checked, copy:$("copy").value,
    limit:$("limit").value.trim()
  };
  try { parseChecklist(input.rules); } catch(e) {failure(e.message);return;}
  if(input.actual && !input.expected) { failure("请先填写要求的主题，或删除准备发送的主题以跳过。");return; }
  const selected = picked;
  request = {demo,input};
  state("检查中","");
  node($("report"),"p","正在本机读取目录并分配材料…");
  queue.run(()=>demo?null:selected.arrayBuffer(),request);
}
function deselect() {
  picked = null;
  $("file").value="";
  $("fileTitle").textContent="选择 ZIP 文件，或拖放到这里";
  $("fileSub").textContent="上限 64 MiB，文件不会上传";
  clearResult();
}
function choose(file) {
  if(!file) return;
  deselect();
  if(!/\.zip$/i.test(file.name)) {failure("这里只接受 .zip 文件。请将材料压缩为 ZIP 后再试。");return;}
  if(file.size > MAX_BYTES) {failure("所选压缩包超过了 64 MiB 上限。请移除不需要的材料。");return;}
  if(!file.size) {failure("所选文件为空，请重新打包。");return;}
  picked = file;
  $("fileTitle").textContent=pathText(file.name);
  $("fileSub").textContent=(file.size < 1048576 ? Math.ceil(file.size/1024)+" KiB" : (file.size/1048576).toFixed(2)+" MiB")+"　·　点击更换";
  clearResult();
}
$("drop").addEventListener("dragover",e=>{e.preventDefault();$("drop").classList.add("drag")});
$("drop").addEventListener("dragleave",()=>$("drop").classList.remove("drag"));
window.addEventListener("dragover", e=>e.preventDefault());
window.addEventListener("drop",e=>{
  e.preventDefault(); $("drop").classList.remove("drag");
  if (!$("drop").contains(e.target)) return;
  const files=e.dataTransfer.files;
  if(files.length===1) choose(files[0]);
  else {deselect();failure("请一次只拖入一个 ZIP 文件。");}
});
$("file").addEventListener("change",e=>choose(e.target.files[0]));
$("preset").addEventListener("change",e=>{
  if(presets[e.target.value]) $("rules").value=presets[e.target.value];
  clearResult();
});
$("inputs").addEventListener("input",e=>{
  if(e.target.id==="rules") $("preset").value="custom";
  if(e.target.id!=="file") clearResult();
});
$("inputs").addEventListener("submit",e=>{e.preventDefault();run(null)});
$("demoMiss").onclick=()=>run("missing");
$("demoReady").onclick=()=>run("ready");
$("how").onclick=()=>{
  $("guide").hidden=!$("guide").hidden;
  $("how").setAttribute("aria-expanded",String(!$("guide").hidden));
};
function reset(){
  $("inputs").reset();
  $("more").open=false;
  $("rules").value=presets.design;
  deselect();
}
$("reset").onclick=reset;
window.addEventListener("pagehide",()=>{
  queue.cancel();
  if(workerURL)URL.revokeObjectURL(workerURL);
  if(engineURL)URL.revokeObjectURL(engineURL);
  engineURL=workerURL=null;
});
window.addEventListener("pageshow",e=>{if(e.persisted) reset()});
reset();
