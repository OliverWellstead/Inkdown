import "katex/dist/katex.min.css";
import "./styles.css";
import { InkdownApp } from "./ui/app";

const root = document.getElementById("app");
if (!root) throw new Error("Inkdown Web could not find its root element.");
new InkdownApp(root);
