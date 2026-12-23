classdef WatermarkProcessor < handle
    properties
        image
    end

    methods
        function obj = WatermarkProcessor(imagePath)
            obj.image = imread(imagePath);
            validateattributes(obj.image, {'uint8'}, {'nonempty'});
        end

        function inject(obj, watermark, marker)
            frame = [marker watermark];
            validateattributes(frame, {'char'}, {'row', 'nonempty'});
            if any(frame ~= '0' & frame ~= '1')
                error('RepetitiveInk:InvalidBits', 'Watermark and marker must contain binary digits.');
            end
            if numel(frame) > numel(obj.image)
                error('RepetitiveInk:ImageTooSmall', 'Watermark too large for the image.');
            end
            if ~isempty(marker) && numel(strfind([frame frame(1:numel(marker)-1)], marker)) ~= 1
                error('RepetitiveInk:MarkerCollision', 'Marker also occurs inside the repeated frame. Use embedText for text.');
            end
            obj.injectSequential(frame);
        end

        function injectSequential(obj, watermark)
            validateattributes(watermark, {'char'}, {'row', 'nonempty'});
            if any(watermark ~= '0' & watermark ~= '1')
                error('RepetitiveInk:InvalidBits', 'Watermark must contain binary digits.');
            end
            pixels = permute(obj.image, [3 2 1]);
            positions = mod(0:numel(pixels)-1, numel(watermark)) + 1;
            bits = reshape(watermark(positions) == '1', size(pixels));
            pixels = bitor(bitand(pixels, uint8(254)), uint8(bits));
            obj.image = ipermute(pixels, [3 2 1]);
        end

        function saveImage(obj, outputPath, ratio)
            obj.saveCrop(outputPath, ratio / 100);
        end

        function saveCrop(obj, outputPath, fraction)
            validateattributes(fraction, {'numeric'}, {'real', 'scalar', '>', 0, '<=', 1});
            [~, ~, extension] = fileparts(outputPath);
            if ~any(strcmpi(extension, {'.tif', '.tiff', '.png'}))
                error('RepetitiveInk:LossyOutput', 'Output must be a TIFF or PNG file.');
            end
            [height, width, ~] = size(obj.image);
            kept = round(fraction * [height width]);
            if any(kept == 0)
                error('RepetitiveInk:EmptyCrop', 'Crop must retain at least one pixel in each dimension.');
            end
            start = round(([height width] - kept) / 2) + 1;
            imwrite(obj.image(start(1):start(1)+kept(1)-1, ...
                start(2):start(2)+kept(2)-1, :), outputPath);
        end
    end
end
