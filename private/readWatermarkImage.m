function image = readWatermarkImage(path)
    info = imfinfo(path);
    if any(strcmpi(info(1).Format, {'png', 'ico', 'cur'}))
        [image, map, alpha] = imread(path);
        if ~isempty(alpha)
            error('RepetitiveInk:UnsupportedImage', 'Image transparency is unsupported.');
        end
    else
        [image, map] = imread(path);
    end
    if ~isempty(map)
        error('RepetitiveInk:IndexedImage', 'Convert indexed images to RGB or grayscale first.');
    end
    validateattributes(image, {'uint8'}, {'nonempty'});
    if ndims(image) > 3 || ~ismember(size(image, 3), [1 3])
        error('RepetitiveInk:UnsupportedImage', 'Use an RGB or grayscale image.');
    end
end
