#!/usr/bin/env bash
set -e

#############################################
# Build FFmpeg 6.0.1 + Decord (CPU, ARM64)
# GCC: 15.1.0 (user accepted risk)
# Python: 3.10.x (Conda)
# Paths:
#   FFmpeg → /scratch/11177/yulei/ffmpeg-6.0.1
#   Decord → /scratch/11177/yulei/decord
#############################################

# Adjust if needed
FFMPEG_DIR="/scratch/11177/yulei/ffmpeg-6.0.1"
DECORD_SRC="/scratch/11177/yulei/decord"
DECORD_BUILD="$DECORD_SRC/build"

echo ">>> Using FFmpeg prefix: $FFMPEG_DIR"
echo ">>> Using Decord source: $DECORD_SRC"
echo

# -----------------------------------------------------------------------------
# 1. Build FFmpeg 6.0.1 (static, CPU-only, for decord)
# -----------------------------------------------------------------------------
mkdir -p "$FFMPEG_DIR"
cd /scratch/11177/yulei

if [ ! -f ffmpeg-6.0.1.tar.gz ]; then
    echo ">>> Downloading FFmpeg 6.0.1 source..."
    wget https://github.com/FFmpeg/FFmpeg/archive/refs/tags/n6.0.1.tar.gz -O ffmpeg-6.0.1.tar.gz
fi

rm -rf FFmpeg-n6.0.1
tar -xzf ffmpeg-6.0.1.tar.gz

# Yu: just specify and build anywhere you like
# mv FFmpeg-n6.0.1 ffmpeg-6.0.1-src
# cd ffmpeg-6.0.1-src

echo ">>> Configuring FFmpeg (this may take a while)..."
./configure \
    --prefix="$FFMPEG_DIR" \
    --disable-gpu \
    --disable-nvenc \
    --disable-cuvid \
    --disable-vaapi \
    --disable-vdpau \
    --enable-pic \
    --enable-static \
    --disable-debug \
    --disable-doc \
    --enable-shared \
    --disable-programs \
    --disable-postproc

echo ">>> Building FFmpeg..."
make -j$(nproc)

echo ">>> Installing FFmpeg..."
make install


# # Yu: configure paths so builds & runtime find FFmpeg libs/headers
export PKG_CONFIG_PATH=$FFMPEG_DIR/lib/pkgconfig:$PKG_CONFIG_PATH
export LD_LIBRARY_PATH=$FFMPEG_DIR/lib:$LD_LIBRARY_PATH
export C_INCLUDE_PATH=$FFMPEG_DIR/include:$C_INCLUDE_PATH
export CPLUS_INCLUDE_PATH=$FFMPEG_DIR/include:$CPLUS_INCLUDE_PATH


# -----------------------------------------------------------------------------
# 2. Patch Decord for GCC 15 + FFmpeg 6
# -----------------------------------------------------------------------------
echo ">>> Cloning Decord..."
rm -rf "$DECORD_SRC"
git clone --recursive https://github.com/dmlc/decord.git "$DECORD_SRC"
cd "$DECORD_SRC"

# Yu: needs to double here, but important here.
echo ">>> Applying FFmpeg 6 compatibility patch..."
sed -i 's/AVCodec \*dec;/const AVCodec *cdec; AVCodec *dec;/g' src/video/video_reader.cc
sed -i 's/int st_nb = av_find_best_stream([^;]*);/int st_nb = av_find_best_stream(fmt_ctx_.get(), AVMEDIA_TYPE_VIDEO, stream_nb, -1, &cdec, 0); dec = const_cast<AVCodec *>(cdec);/' src/video/video_reader.cc

# -----------------------------------------------------------------------------
# 3. Build Decord C++ library
# -----------------------------------------------------------------------------
echo ">>> Building Decord C++ core..."
mkdir -p "$DECORD_BUILD"
cd "$DECORD_BUILD"


# Yu: !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
# Disable audio (optional but recommended)

# Step1 : lease disable audio if necessary, you need to delete some files 
if [ -d src/audio ]; then
    mv src/audio src/audio.disabled
fi

# Step 2: and modify one head file ffmpeg_common.h
# # // Add this at the top, after #include statements
# #ifndef DECORD_AVBSF_PATCH
# #define DECORD_AVBSF_PATCH

# #ifndef AVBSFContext
# using AVBSFContext = void;
# inline void av_bsf_free(AVBSFContext**) {}
# #endif

# #endif // DECORD_AVBSF_PATCH



cmake .. \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$FFMPEG_DIR" \
    -DUSE_CUDA=OFF \
    -DUSE_OPENCL=OFF \
    -DUSE_LIBAV=ON \
    -DENABLE_NEON=ON \
    -DFFMPEG_ROOT="$FFMPEG_DIR" \
    -DCMAKE_PREFIX_PATH="$FFMPEG_DIR" \
    -DCMAKE_BUILD_RPATH="$FFMPEG_DIR/lib" \
    -DCMAKE_INSTALL_RPATH="$FFMPEG_DIR/lib"

cmake --build . -j$(nproc)

# -----------------------------------------------------------------------------
# 4. Install Python bindings into current conda env
# -----------------------------------------------------------------------------
echo ">>> Installing Decord Python package..."
cd "$DECORD_SRC/python"
python setup.py install --user

# # -----------------------------------------------------------------------------
# # 5. Add environment variables
# # -----------------------------------------------------------------------------
# echo ">>> Updating ~/.bashrc with FFmpeg paths..."
# {
# echo ""
# echo "# >>> Decord + FFmpeg setup >>>"
# echo "export FFMPEG_DIR=\"$FFMPEG_DIR\""
# echo "export LD_LIBRARY_PATH=\"\$FFMPEG_DIR/lib:\$LD_LIBRARY_PATH\""
# echo "export LIBRARY_PATH=\"\$FFMPEG_DIR/lib:\$LIBRARY_PATH\""
# echo "export CPATH=\"\$FFMPEG_DIR/include:\$CPATH\""
# echo "# <<< Decord setup <<<"
# } >> ~/.bashrc

# echo ">>> Done!"
# echo "Run: source ~/.bashrc"
# echo
echo "Test with:"
echo 'python -c "import decord; print(decord.__version__); from decord import VideoReader; print(VideoReader)"'
