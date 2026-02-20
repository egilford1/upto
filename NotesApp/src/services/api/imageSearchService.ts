import axios from 'axios';
import { ImageSearchResult } from '../../types/models';

const SERPER_API_URL = 'https://google.serper.dev/images';
// Note: This API key is from the Swift app. In production, move to Firebase Functions
const SERPER_API_KEY = '0bea5cf7eb17dcebcc4619b8286aa115176857db';

interface SerperImageResult {
  imageUrl: string;
  title?: string;
  link?: string;
  source?: string;
}

interface SerperResponse {
  images: SerperImageResult[];
}

/**
 * Search for images using Serper API
 * @param query - Search query
 * @returns Array of image URLs
 */
export const searchImages = async (query: string): Promise<string[]> => {
  try {
    if (!query.trim()) {
      return [];
    }

    const response = await axios.post<SerperResponse>(
      SERPER_API_URL,
      { q: query },
      {
        headers: {
          'X-API-KEY': SERPER_API_KEY,
          'Content-Type': 'application/json',
        },
        timeout: 10000, // 10 second timeout
      }
    );

    if (response.data && response.data.images) {
      return response.data.images.map((img) => img.imageUrl);
    }

    return [];
  } catch (error) {
    if (axios.isAxiosError(error)) {
      if (error.response?.status === 403) {
        console.error('Serper API: 403 Forbidden - API key may be invalid');
        throw new Error('Image search service unavailable');
      }
      if (error.code === 'ECONNABORTED') {
        throw new Error('Image search timed out');
      }
    }
    console.error('Error searching images:', error);
    throw error;
  }
};

/**
 * Search for images with detailed results
 * @param query - Search query
 * @returns Array of image search results with metadata
 */
export const searchImagesDetailed = async (
  query: string
): Promise<ImageSearchResult[]> => {
  try {
    if (!query.trim()) {
      return [];
    }

    const response = await axios.post<SerperResponse>(
      SERPER_API_URL,
      { q: query },
      {
        headers: {
          'X-API-KEY': SERPER_API_KEY,
          'Content-Type': 'application/json',
        },
        timeout: 10000,
      }
    );

    if (response.data && response.data.images) {
      return response.data.images.map((img) => ({
        imageUrl: img.imageUrl,
        title: img.title,
        source: img.source,
      }));
    }

    return [];
  } catch (error) {
    console.error('Error searching images (detailed):', error);
    throw error;
  }
};
