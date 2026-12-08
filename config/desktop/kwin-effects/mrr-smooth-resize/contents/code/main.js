// Firefox-only resize preview. Does not change the client geometry or renderer.
// Match the requested interactive rectangle while the last client buffer is shown.
"use strict";

class ResponsiveResize {
    constructor() {
        this.active = null;
        this.target = null;
        this.animation = null;
        this.steps = 0;
        this.buffers = 0;
        this.finishing = false;
        effects.windowAdded.connect(w => this.manage(w));
        effects.windowClosed.connect(w => { if (w === this.active) this.clear(); });
        effect.animationEnded.connect(w => {
            if (w === this.active && this.finishing) this.clear();
        });
        for (const w of effects.stackingOrder) this.manage(w);
        print("MRR_SMOOTH_RESIZE loaded");
    }

    manage(w) {
        w.windowStartUserMovedResized.connect(window => {
            this.clear();
            if (!window.resize || !window.normalWindow ||
                !/firefox/i.test(window.windowClass)) return;
            this.active = window;
            this.target = Object.assign({}, window.geometry);
            this.steps = this.buffers = 0;
            this.finishing = false;
            print("MRR_SMOOTH_RESIZE started");
        });
        w.windowStepUserMovedResized.connect((window, geometry) => {
            if (window !== this.active || this.finishing) return;
            this.target = Object.assign({}, geometry);
            ++this.steps;
            this.paint();
        });
        w.windowFrameGeometryChanged.connect(window => {
            if (window !== this.active) return;
            ++this.buffers;
            const g = window.geometry, t = this.target;
            if (this.finishing && Math.abs(g.width-t.width)<1 &&
                Math.abs(g.height-t.height)<1 && Math.abs(g.x-t.x)<1 && Math.abs(g.y-t.y)<1) {
                this.clear();
            } else if (!this.finishing) {
                this.paint();
            }
        });
        w.windowFinishUserMovedResized.connect(window => {
            if (window !== this.active) return;
            print("MRR_SMOOTH_RESIZE finished steps=" + this.steps + " buffers=" + this.buffers);
            // End immediately. The client still receives the final resize normally;
            // no persistent texture transform survives a finish/cancel operation.
            this.clear();
        });
    }

    paint() {
        const w = this.active, g = w.geometry, t = this.target;
        if (!t || t.width <= 0 || t.height <= 0) return;
        if (this.animation) { cancel(this.animation); this.animation = null; }
        // Effect.Size scales about the center, hence the matching translation.
        const size = {value1:t.width, value2:t.height};
        const offset = {value1:t.x-g.x+(t.width-g.width)/2,
                        value2:t.y-g.y+(t.height-g.height)/2};
        this.animation = set({window:w, duration:1, animations:[
            {type:Effect.Size, from:size, to:size},
            {type:Effect.Translation, from:offset, to:offset}
        ]});
    }

    clear() {
        const animation = this.animation;
        this.active = this.target = this.animation = null;
        this.finishing = false;
        if (animation) cancel(animation);
    }
}
new ResponsiveResize();
