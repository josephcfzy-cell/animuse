"""R13 independent optics measurement of exported, reopened smart-camera projects.

Uses the real standalone runtime in an offline Chromium. Optical targets are
derived from the authored fixture, never read from Animuse matrices, projected
coordinates, filters, SVG attributes or screenshots of a reference export.
"""
import argparse
import io
import os
import shutil
from math import radians, tan, sin, cos, sqrt
from pathlib import Path

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright


MARKS = [(210,132,22,7), (320,180,14,10), (510,288,42,15)]
CENTER = np.array([320,180])


def axis(yaw, pitch):
    x,y = radians(yaw),radians(pitch)
    return np.array([sin(x)*cos(y),sin(y),cos(x)*cos(y)])


def ray(x, y, z, u):
    # World geometry in metres, then camera orientation from unit vectors.
    metres = 20*tan(radians(30))/640
    point = np.array([(x-320)*metres,(y-180)*metres,z])
    eye = np.array([0,0,10]) - (10-.8*u)*axis(15*u,-4*u)
    gaze = axis(12*u,-3*u)
    right = np.cross([0,1,0],gaze)
    right /= np.linalg.norm(right)
    down = np.cross(gaze,right)
    vector = point-eye
    focal = 320/tan(radians((61-5*u)/2))
    roll = radians(-1+7*u)
    rotation = [[cos(roll),sin(roll)],[-sin(roll),cos(roll)]]
    offsets = np.dot([right,down],vector) * focal / np.dot(gaze,vector)
    return CENTER + np.dot(rotation,offsets)


def expected(scene, mark, u):
    x,y,size,z = mark
    if scene == "orbit":
        return ray(x,y,z,u),None,None
    focus = 7+8*u
    if scene == "parallel":
        strength = .1+.8*u
        sigma = (8+14*u)*abs(10/z-10/focus)
    else:
        strength = .6
        # Gaussian with the same second moment as a thin-lens disc.
        focal = 140+56*u
        stop = 1.8+.7*u
        sensor = 44-20*u
        circle = focal**2 * abs(z-focus) / (stop*z*(1000*focus-focal))
        sigma = circle * 160/sensor
    scale = 1+strength*(10/z-1)
    return CENTER+scale*(np.array([x,y])-CENTER),size*scale,sigma


def measure(rgb, component, side):
    channel = rgb[:,:,component].astype(float)
    power = channel.sum()
    assert power > 24000, ("missing or clipped mark",component,power)
    center,variances = [],[]
    for k in range(2):
        weights = channel.sum(axis=k)/power
        coords = np.arange(weights.size)+.5
        centroid = np.dot(weights,coords)
        center.append(centroid)
        variances.append(np.dot(weights,(coords-centroid)**2))
    blur = None if side is None else sqrt(max(0,np.mean(variances)-side**2/12))
    return center,blur


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory",type=Path)
    parser.add_argument("--controllers",action="store_true")
    args = parser.parse_args()
    folder = args.directory.resolve()
    routes = ["editor","chat","advanced"] if args.controllers else ["editor"]
    shots = [0,6,12,18,24,30,36,42,48,12]
    centers,blurs,errors = [],[],[]
    with sync_playwright() as p:
        browser = p.chromium.launch(
            executable_path=os.environ.get("CAMERA_BROWSER") or shutil.which("chromium"),
            args=["--disable-gpu","--disable-dev-shm-usage"],headless=True)
        page = browser.new_page(viewport={"width":640,"height":360},offline=True)
        page.on("pageerror",lambda e: errors.append(str(e)))
        for scene in ["orbit","parallel","iris"]:
            reference = {}
            for route in routes:
                source = folder/(route+"-"+scene+".html")
                assert source.with_suffix(".animuse-pack").is_file(),source
                if route != "editor":
                    assert source.with_suffix(".receipt.json").is_file(),source
                page.goto(source.as_uri())
                stats = []
                for frame in shots:
                    page.evaluate("""f=>{
                       document.getElementById("play").style.display="none";
                       window.Animuse.render(f);
                    }""",frame)
                    data = page.screenshot()
                    rgb = np.array(Image.open(io.BytesIO(data)).convert("RGB"))
                    if frame in reference:
                        assert np.array_equal(rgb,reference[frame]),(scene,route,frame,"different replay")
                    else:
                        reference[frame] = rgb
                    if frame in [0,24,48]:
                        source.with_name(source.stem+'-'+str(frame)+'.png').write_bytes(data)
                    for color,mark in enumerate(MARKS):
                        point,side,sigma = expected(scene,mark,frame/48)
                        center,blur = measure(rgb,color,side)
                        error = np.linalg.norm(point-center)
                        centers.append(error)
                        assert error < 1.6,(scene,route,frame,color,center,point,error)
                        if sigma is not None:
                            blurs.append(abs(sigma-blur))
                            assert abs(sigma-blur) < 1.6,(scene,route,frame,color,blur,sigma)
                        if frame in [0,24,48] and color == 0:
                            stats.append(round(float(center[0] if scene=="orbit" else blur),2))
                if scene == "orbit":
                    assert abs(stats[2]-stats[0])>45,stats
                else:
                    assert stats[0] < 1 and stats[2] > 6,stats
                print(scene,route,"near X" if scene=="orbit" else "near measured defocus sigma",stats)
        assert not errors,errors
        print("PASS R13 OUTPUT: offline Chromium",browser.version,
              f"{len(centers)} independent centre measurements, max error {max(centers):.3f}px;",
              f"{len(blurs)} optical blur measurements, max error {max(blurs):.3f}px;",
              "matching editor/chat/advanced pixels and reverse seek." if args.controllers else "editor and reverse seek.")
        browser.close()


if __name__ == "__main__":
    main()
